import { randomUUID } from "node:crypto";
import { z } from "zod";
import { audit, digest, one, Problem, requireThat, store } from "./db";
import { hashPassword, passwordInput, phoneInput, secret } from "./identity";

// Forgot-password by SMS OTP (Tawked Verify). Public routes, iPhone first.
// The Tawked application key lives only in the TAWKED_API_KEY env var.
// Flow: request (send code) -> verify (code only, returns a short-lived
// reset token, password untouched) -> confirm (token + new password).
// The old single-step confirm with {phone, code, password} still works so
// an older app build is not stranded.
const TAWKED_BASE = "https://tawked.com/v1";
const RESET_TTL_MINUTES = 10;
const TOKEN_TTL_MINUTES = 10;

export const resetRequestSchema = z.object({
  phone: phoneInput,
  locale: z.enum(["ar", "en"]).optional(),
});
export const resetVerifySchema = z.object({
  phone: phoneInput,
  code: z.string().trim().regex(/^\d{4,8}$/),
});
export const resetConfirmSchema = z.object({
  phone: phoneInput,
  code: z.string().trim().regex(/^\d{4,8}$/).optional(),
  reset_token: z.string().trim().min(20).max(120).optional(),
  password: passwordInput,
}).refine(input => Boolean(input.code) !== Boolean(input.reset_token), {
  message: "code or reset_token is required",
});

// Stored numbers may carry spaces, dashes, parentheses, Arabic digits, or a
// different international spelling (00966..., 966..., 05..., 5...). Match on
// digits only: normalize the stored value in SQL and compare against every
// digit spelling of the canonical number the app sends.
const STORED_DIGITS =
  "regexp_replace(translate(phone,'٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹','01234567890123456789'),'[^0-9]','','g')";
const USER_STORED_DIGITS = STORED_DIGITS.replace("phone", "u.phone");

function phoneDigitVariants(phone: string): string[] {
  const digits = phone.replace(/\D/g, "");
  const variants = new Set([digits, "00" + digits]);
  if (digits.startsWith("9665") && digits.length === 12) {
    variants.add("0" + digits.slice(3));
    variants.add(digits.slice(3));
    variants.add("00966" + digits.slice(3));
  }
  return [...variants];
}

// On Vercel the platform sets x-vercel-forwarded-for/x-real-ip itself, so
// they are trustworthy there without any env opt-in. The old code required
// TRUST_PROXY=1, which was never set, so ip was always "" and the per-IP
// limit below never ran at all. TRUST_PROXY=0 still disables it explicitly
// for a self-hosted deployment behind an untrusted proxy.
const ipOf = (r: Request) => {
  if (process.env.TRUST_PROXY === "0") return "";
  const raw = r.headers.get("x-vercel-forwarded-for")
    ?? r.headers.get("x-real-ip")
    ?? r.headers.get("x-forwarded-for")?.split(",")[0]
    ?? "";
  const ip = raw.trim().slice(0, 70);
  return /^[0-9a-fA-F.:]+$/.test(ip) ? ip : "";
};

async function rateLimit(key: string, max: number, windowMinutes = 15) {
  const db = await store();
  const limit = await one(db, `INSERT INTO login_limits VALUES($1,1,now()) ON CONFLICT(key) DO UPDATE SET
    attempts=CASE WHEN login_limits.since<now()-($2||' minutes')::interval THEN 1 ELSE login_limits.attempts+1 END,
    since=CASE WHEN login_limits.since<now()-($2||' minutes')::interval THEN now() ELSE login_limits.since END RETURNING attempts`, [key, String(windowMinutes)]);
  requireThat(limit.attempts <= max, 429, "rate_limited");
}

// Stable idempotency key per phone per minute: a network retry inside the
// same minute replays the same Tawked send instead of texting (and billing)
// twice, while the app's 60-second resend cooldown always lands in a later
// window and therefore sends a fresh code.
function idempotencyKey(phone: string): string {
  const window = Math.floor(Date.now() / 60_000);
  const hex = digest(`password-reset:${phone}:${window}`);
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20, 32)}`;
}

async function tawked(path: string, body: Record<string, unknown>, idempotencyPhone?: string) {
  const key = process.env.TAWKED_API_KEY?.trim();
  if (!key) {
    console.error("[password-reset] setup error: TAWKED_API_KEY env var is missing");
    return null;
  }
  try {
    const res = await fetch(TAWKED_BASE + path, {
      method: "POST",
      redirect: "error",
      signal: AbortSignal.timeout(12_000),
      headers: {
        "Content-Type": "application/json",
        Authorization: "Bearer " + key,
        ...(idempotencyPhone ? { "Idempotency-Key": idempotencyKey(idempotencyPhone) } : {}),
      },
      body: JSON.stringify(body),
    });
    const data = (await res.json().catch(() => null)) as Record<string, unknown> | null;
    if (!res.ok) {
      console.error("[password-reset] tawked http failure", path, res.status,
        String(data?.error ?? data?.status ?? "unknown").slice(0, 80));
      return null;
    }
    return data;
  } catch (error) {
    console.error("[password-reset] tawked request failed", path,
      error instanceof Error ? error.name : "Error");
    return null;
  }
}

async function findUser(phone: string) {
  const db = await store();
  return one(db,
    `SELECT id FROM users WHERE ${STORED_DIGITS}=ANY($1::text[])
       AND deleted_at IS NULL AND account_ready AND active`,
    [phoneDigitVariants(phone)]);
}

async function latestReset(phone: string) {
  const db = await store();
  return one(db,
    `SELECT r.id, r.verification_id, r.user_id, r.verified_at FROM password_resets r
     JOIN users u ON u.id=r.user_id
     WHERE ${USER_STORED_DIGITS}=ANY($1::text[])
       AND u.deleted_at IS NULL AND u.account_ready AND u.active
       AND r.used_at IS NULL AND r.expires_at>now()
     ORDER BY r.created_at DESC LIMIT 1`,
    [phoneDigitVariants(phone)]);
}

// Opportunistic cleanup on use (no cron): finished/expired reset rows and
// stale rate-limit keys do not accumulate forever.
let lastResetPruneAt = 0;
async function pruneResetTables(): Promise<void> {
  if (Date.now() - lastResetPruneAt < 10 * 60_000) return;
  lastResetPruneAt = Date.now();
  try {
    const db = await store();
    await db.query(
      `DELETE FROM password_resets
       WHERE (used_at IS NOT NULL AND used_at<now()-interval '30 days')
          OR (used_at IS NULL AND expires_at<now()-interval '30 days')`);
    await db.query("DELETE FROM login_limits WHERE since<now()-interval '1 day'");
    await db.query(
      `DELETE FROM audit WHERE created_at<now()-interval '180 days'
         AND action LIKE 'password_reset_%'`);
  } catch (error) {
    console.error("[password-reset] prune failed", error instanceof Error ? error.name : "Error");
  }
}

// Atomic claim BEFORE the Tawked check closes the double-submit race: one
// request claims the reset row, the other gets an honest "check in
// progress" instead of "wrong code" after the password already changed.
// The claim lives in its own columns (migration 041), never touching
// verified_at/reset_token_hash, so a failed or malicious check cannot
// invalidate an already-verified token. A failed check releases the
// claim for an immediate retry; a crashed claim frees itself in 30s.
async function claimResetForCheck(resetId: string, claim: string): Promise<boolean> {
  const db = await store();
  const claimed = await one(db,
    `UPDATE password_resets
     SET check_claim_hash=$2, check_claimed_at=now()
     WHERE id=$1 AND used_at IS NULL AND expires_at>now()
       AND (check_claimed_at IS NULL OR check_claimed_at<now()-interval '30 seconds')
     RETURNING id`,
    [resetId, digest(claim)]);
  return Boolean(claimed);
}

async function releaseResetClaim(resetId: string, claim: string): Promise<void> {
  const db = await store();
  await db.query(
    `UPDATE password_resets
     SET check_claim_hash=NULL, check_claimed_at=NULL
     WHERE id=$1 AND used_at IS NULL AND check_claim_hash=$2`,
    [resetId, digest(claim)]).catch(() => undefined);
}

// A reset that already completed moments ago (the winning twin of a
// double submit) answers honestly instead of looking like a wrong code.
async function recentlyUsedReset(phone: string) {
  const db = await store();
  return one(db,
    `SELECT r.id FROM password_resets r
     JOIN users u ON u.id=r.user_id
     WHERE ${USER_STORED_DIGITS}=ANY($1::text[])
       AND r.used_at IS NOT NULL AND r.used_at>now()-interval '5 minutes'
     ORDER BY r.used_at DESC LIMIT 1`,
    [phoneDigitVariants(phone)]);
}

async function checkCodeWithTawked(verificationId: string, code: string) {
  const checked = await tawked("/verify/check", { id: verificationId, code });
  requireThat(checked, 503, "service_unavailable");
  const status = String(checked.status ?? "");
  if (checked.verified !== true && status !== "verified") {
    if (status === "expired") throw new Problem(422, "code_expired");
    if (status === "too_many_attempts") throw new Problem(429, "too_many_attempts");
    throw new Problem(422, "invalid_code");
  }
}

// The owner explicitly chose an honest answer over the generic one: an
// unregistered number gets "user not found" in the UI instead of a fake
// "code on its way". The rate limit is consumed only after the number
// matches a real user, so mistyped numbers never lock the owner out.
export async function requestPasswordReset(req: Request, input: z.infer<typeof resetRequestSchema>) {
  await pruneResetTables();
  const ip = ipOf(req);
  const user = await findUser(input.phone);
  requireThat(user, 404, "user_not_found");
  // Strict send limits. The old cap was only 3 per 15 minutes with no
  // daily ceiling and a per-IP cap that never ran (see ipOf), so anyone
  // who knew a registered number could text it 3 codes every quarter
  // hour all day: 20+ codes in a day without the owner asking once.
  // Now: one send per minute per account (the app resend cooldown is
  // already 60s), 3 per hour and 5 per day per account, 10 per hour and
  // 20 per day per IP, and a global daily ceiling against SMS bombing
  // many numbers. Keyed by account id, not phone spelling.
  await rateLimit("reset-send-cooldown:user:" + user.id, 1, 1);
  await rateLimit("reset-send-hour:user:" + user.id, 3, 60);
  await rateLimit("reset-send-day:user:" + user.id, 5, 24 * 60);
  if (ip) {
    await rateLimit("reset-send-hour:ip:" + digest(ip), 10, 60);
    await rateLimit("reset-send-day:ip:" + digest(ip), 20, 24 * 60);
  }
  await rateLimit("reset-send-day:global", 200, 24 * 60);
  const started = await tawked("/verify/start",
    { to: input.phone, lang: input.locale === "en" ? "en" : "ar" }, input.phone);
  const verificationId = typeof started?.id === "string" ? started.id : null;
  requireThat(verificationId, 503, "service_unavailable");
  const db = await store();
  await db.query(
    `INSERT INTO password_resets(id,user_id,verification_id,expires_at)
     VALUES($1,$2,$3,now()+($4||' minutes')::interval)`,
    [randomUUID(), user.id, verificationId, String(RESET_TTL_MINUTES)]);
  await audit(db, user.id, "password_reset_requested", user.id, { ip });
  console.info("[password-reset] code sent ip_hash=" + (ip ? digest(ip).slice(0, 12) : "none"));
  return { ok: true };
}

// Code-only step: proves the code and hands back a short-lived token. The
// password is not touched here, so the app can show the code screen and the
// new-password screen as two fully separate steps.
export async function verifyPasswordReset(req: Request, input: z.infer<typeof resetVerifySchema>) {
  await pruneResetTables();
  const ip = ipOf(req);
  const reset = await latestReset(input.phone);
  if (!reset) {
    if (await recentlyUsedReset(input.phone)) throw new Problem(409, "password_already_changed");
    throw new Problem(422, "invalid_code");
  }
  await rateLimit("reset-check:phone:" + digest(input.phone), 10);
  if (ip) await rateLimit("reset-check:ip:" + digest(ip), 40);
  const claim = secret();
  requireThat(await claimResetForCheck(reset.id, claim), 409, "code_check_in_progress");
  try {
    await checkCodeWithTawked(reset.verification_id, input.code);
  } catch (error) {
    await releaseResetClaim(reset.id, claim);
    throw error;
  }
  const token = secret();
  const db = await store();
  const verified = await one(db,
    `UPDATE password_resets
     SET verified_at=now(), reset_token_hash=$2,
         token_expires_at=now()+($3||' minutes')::interval,
         check_claim_hash=NULL, check_claimed_at=NULL
     WHERE id=$1 AND used_at IS NULL AND expires_at>now()
       AND check_claim_hash=$4
     RETURNING id`,
    [reset.id, digest(token), String(TOKEN_TTL_MINUTES), digest(claim)]);
  requireThat(verified, 422, "code_expired");
  await audit(db, reset.user_id, "password_reset_verified", reset.user_id, { ip });
  return { ok: true, reset_token: token };
}

export async function confirmPasswordReset(req: Request, input: z.infer<typeof resetConfirmSchema>) {
  await pruneResetTables();
  const ip = ipOf(req);
  const db = await store();
  let reset: any;
  if (input.reset_token) {
    reset = await one(db,
      `SELECT r.id, r.user_id FROM password_resets r
       JOIN users u ON u.id=r.user_id
       WHERE ${USER_STORED_DIGITS}=ANY($1::text[])
         AND u.deleted_at IS NULL AND u.account_ready AND u.active
         AND r.used_at IS NULL AND r.verified_at IS NOT NULL
         AND r.reset_token_hash=$2 AND r.token_expires_at>now()
       ORDER BY r.created_at DESC LIMIT 1`,
      [phoneDigitVariants(input.phone), digest(input.reset_token)]);
    if (!reset) {
      const used = await one(db,
        `SELECT id FROM password_resets
         WHERE reset_token_hash=$1 AND used_at IS NOT NULL
           AND used_at>now()-interval '5 minutes' LIMIT 1`,
        [digest(input.reset_token)]);
      if (used) throw new Problem(409, "password_already_changed");
      throw new Problem(422, "code_expired");
    }
  } else {
    const pending = await latestReset(input.phone);
    if (!pending) {
      if (await recentlyUsedReset(input.phone)) throw new Problem(409, "password_already_changed");
      throw new Problem(422, "invalid_code");
    }
    await rateLimit("reset-check:phone:" + digest(input.phone), 10);
    if (ip) await rateLimit("reset-check:ip:" + digest(ip), 40);
    // Same claim-before-check as verify: the twin request gets
    // code_check_in_progress, never invalid_code after a real change.
    const claimToken = secret();
    requireThat(await claimResetForCheck(pending.id, claimToken), 409, "code_check_in_progress");
    try {
      await checkCodeWithTawked(pending.verification_id, input.code as string);
    } catch (error) {
      await releaseResetClaim(pending.id, claimToken);
      throw error;
    }
    reset = { ...pending, claimToken };
  }
  const passwordHash = await hashPassword(input.password);
  const resetId = reset.id;
  const userId = reset.user_id;
  await db.transaction(async tx => {
    const claimed = await one(tx,
      `UPDATE password_resets SET used_at=now(),
         check_claim_hash=NULL, check_claimed_at=NULL
       WHERE id=$1 AND used_at IS NULL
         AND (($2::text IS NULL AND expires_at>now()
               AND ($3::text IS NULL OR check_claim_hash=$3))
           OR ($2::text IS NOT NULL AND reset_token_hash=$2 AND token_expires_at>now()))
       RETURNING user_id`,
      [resetId, input.reset_token ? digest(input.reset_token) : null,
       reset.claimToken ? digest(reset.claimToken) : null]);
    requireThat(claimed, 422, "invalid_code");
    await tx.query(
      "UPDATE users SET password_hash=$2,change_required=false WHERE id=$1 AND active AND deleted_at IS NULL",
      [userId, passwordHash]);
    await tx.query(
      "UPDATE sessions SET revoked_at=now() WHERE user_id=$1 AND revoked_at IS NULL",
      [userId]);
    await tx.query(
      "UPDATE devices SET quick_hash=NULL,quick_password_version=NULL WHERE user_id=$1",
      [userId]);
    await tx.query(
      "UPDATE password_resets SET used_at=now() WHERE user_id=$1 AND used_at IS NULL",
      [userId]);
    await audit(tx, userId, "password_reset_otp", userId, { ip });
  });
  return { ok: true };
}
