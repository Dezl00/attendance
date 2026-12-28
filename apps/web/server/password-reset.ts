import { randomUUID } from "node:crypto";
import { z } from "zod";
import { audit, digest, one, Problem, requireThat, store } from "./db";
import { clientIp, hashPassword, passwordInput, phoneDigitVariants, phoneInput, secret, storedPhoneDigits } from "./identity";
import { sendUserNotification } from "./notifications";

// Forgot-password by SMS OTP (Tawked Verify). Public routes, iPhone first.
// The Tawked application key lives only in the TAWKED_API_KEY env var.
// Flow: request (send code) -> verify (code only, returns a short-lived
// reset token, password untouched) -> confirm (token + new password).
// The old single-step confirm with {phone, code, password} still works so
// an older app build is not stranded.
const TAWKED_BASE = "https://tawked.com/v1";
// EMERGENCY STOP (2026-12-28): unsolicited codes were draining the
// Tawked sending balance, so code sending is paused by default and
// requestPasswordReset refuses before any Tawked call. Re-enable only
// by setting TAWKED_OTP_ENABLED=1 in Vercel Production and redeploying,
// after the source of the unsolicited requests is known.
const otpSendingEnabled = () => process.env.TAWKED_OTP_ENABLED === "1";
export const OTP_SENDING_PAUSED_MESSAGE = "خدمة إرسال رموز التحقق متوقفة مؤقتاً";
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

// Stored-number digit matching lives in identity.ts, shared with login.
const STORED_DIGITS = storedPhoneDigits();
const USER_STORED_DIGITS = storedPhoneDigits("u.phone");

// Client IP comes from identity.clientIp: platform headers on Vercel,
// forwarded headers only behind a trusted proxy (TRUST_PROXY=1).
const ipOf = clientIp;

async function consumeLimit(db: { query: (sql: string, values?: any[]) => Promise<any> }, key: string, windowMinutes: number) {
  await db.query(`INSERT INTO login_limits VALUES($1,1,now()) ON CONFLICT(key) DO UPDATE SET
    attempts=CASE WHEN login_limits.since<now()-($2||' minutes')::interval THEN 1 ELSE login_limits.attempts+1 END,
    since=CASE WHEN login_limits.since<now()-($2||' minutes')::interval THEN now() ELSE login_limits.since END`, [key, String(windowMinutes)]);
}
// Peek every limit before consuming any, atomically: the whole
// check-and-consume runs in one transaction under an advisory lock,
// so parallel requests cannot all pass the peek before any of them
// consumes, and a request rejected by an exhausted IP or global cap
// rolls back without burning the victim account's own send quota.
async function assertRateLimits(limits: [string, number, number][]) {
  const db = await store();
  await db.transaction(async tx => {
    await tx.query("SELECT pg_advisory_xact_lock(hashtext($1))", ["password-reset-rate-limits"]);
    for (const [key, max, windowMinutes] of limits) {
      const row = await one(tx, `SELECT attempts FROM login_limits
        WHERE key=$1 AND since>now()-($2||' minutes')::interval`, [key, String(windowMinutes)]);
      requireThat(!row || row.attempts < max, 429, "rate_limited");
    }
    for (const [key, , windowMinutes] of limits) await consumeLimit(tx, key, windowMinutes);
  });
}
async function rateLimit(key: string, max: number, windowMinutes = 15) {
  await assertRateLimits([[key, max, windowMinutes]]);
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
  // Duplicate spellings of one number: the exact canonical row wins,
  // then the oldest account, deterministically (never an arbitrary row).
  return one(db,
    `SELECT id, role FROM users WHERE ${STORED_DIGITS}=ANY($1::text[])
       AND deleted_at IS NULL AND account_ready AND active
     ORDER BY (phone=$2) DESC, created_at, id LIMIT 1`,
    [phoneDigitVariants(phone), phone]);
}

async function latestReset(phone: string) {
  const db = await store();
  return one(db,
    `SELECT r.id, r.verification_id, r.user_id, r.verified_at FROM password_resets r
     JOIN users u ON u.id=r.user_id
     WHERE ${USER_STORED_DIGITS}=ANY($1::text[])
       AND u.deleted_at IS NULL AND u.account_ready AND u.active
       AND r.used_at IS NULL AND r.expires_at>now()
     ORDER BY (u.phone=$2) DESC, r.created_at DESC, r.id LIMIT 1`,
    [phoneDigitVariants(phone), phone]);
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
    // The audit trail is immutable by trigger (001_initial.sql):
    // password_reset_* rows are kept, never deleted. The old delete
    // here threw on the first old row and aborted the whole prune.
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
     ORDER BY (u.phone=$2) DESC, r.used_at DESC, r.id LIMIT 1`,
    [phoneDigitVariants(phone), phone]);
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
  if (!otpSendingEnabled()) throw new Problem(503, "otp_sending_paused");
  await pruneResetTables();
  const ip = ipOf(req);
  // The owner explicitly kept the honest "user not found" answer, so
  // enumeration is bounded instead: lookups per IP (and a global cap
  // when no trustworthy IP exists) are limited before the lookup,
  // whether the number turns out registered or not.
  if (ip) {
    await assertRateLimits([
      ["reset-lookup-hour:ip:" + digest(ip), 30, 60],
      ["reset-lookup-day:ip:" + digest(ip), 100, 24 * 60],
    ]);
  } else {
    await rateLimit("reset-lookup-day:global", 1000, 24 * 60);
  }
  const user = await findUser(input.phone);
  requireThat(user, 404, "user_not_found");
  // Strict send limits, keyed by account id, not phone spelling.
  // Tightened 2026-12-28 after external requests from a US exit sent
  // unsolicited codes to the owner and drained the Tawked balance:
  // account 1/minute, 2/hour, 3/day; one IP 10/hour and 20/day
  // overall and at most 2/hour and 3/day to a single account; the
  // whole app at most 50 codes/day. Per-IP caps only bind when a
  // trustworthy IP exists, which clientIp now guarantees on Vercel.
  await assertRateLimits([
    ...(ip ? [
      ["reset-send-hour:ip:" + digest(ip), 10, 60] as [string, number, number],
      ["reset-send-day:ip:" + digest(ip), 20, 24 * 60] as [string, number, number],
      ["reset-send-hour:user-ip:" + user.id + ":" + digest(ip), 2, 60] as [string, number, number],
      ["reset-send-day:user-ip:" + user.id + ":" + digest(ip), 3, 24 * 60] as [string, number, number],
    ] : []),
    ["reset-send-day:global", 50, 24 * 60],
    ["reset-send-cooldown:user:" + user.id, 1, 1],
    ["reset-send-hour:user:" + user.id, 2, 60],
    ["reset-send-day:user:" + user.id, 3, 24 * 60],
  ]);
  const started = await tawked("/verify/start",
    { to: input.phone, lang: input.locale === "en" ? "en" : "ar" }, input.phone);
  const verificationId = typeof started?.id === "string" ? started.id : null;
  requireThat(verificationId, 503, "service_unavailable");
  const db = await store();
  await db.query(
    `INSERT INTO password_resets(id,user_id,verification_id,expires_at)
     VALUES($1,$2,$3,now()+($4||' minutes')::interval)`,
    [randomUUID(), user.id, verificationId, String(RESET_TTL_MINUTES)]);
  const ipHash = ip ? digest(ip).slice(0, 12) : "none";
  await audit(db, user.id, "password_reset_requested", user.id, { ip, ip_hash: ipHash });
  console.info("[password-reset] code sent ip_hash=" + ipHash
    + (user.role === "owner" ? " owner_account=1" : ""));
  // Immediate alert on the owner's own account through the existing
  // inbox/push channel, so an unsolicited request is visible at once
  // instead of only as an SMS. The code itself is never included,
  // and a notification failure never fails the reset request.
  if (user.role === "owner") {
    try {
      await sendUserNotification(db, user.id, {
        title: "طلب استعادة كلمة سر لحسابك",
        body: "وصل طلب رمز تحقق لاستعادة كلمة سر حساب المالك. بصمة مصدر الطلب: " + ipHash
          + ". لو ما طلبتش الرمز تجاهله، ولا تشاركه مع أي حد.",
      });
    } catch (error) {
      console.error("[password-reset] owner alert failed",
        error instanceof Error ? error.name : "Error");
    }
  }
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
  await assertRateLimits([
    ...(ip ? [
      ["reset-check:phone-ip:" + digest(input.phone + "|" + ip), 5, 15] as [string, number, number],
      ["reset-check:ip:" + digest(ip), 40, 15] as [string, number, number],
    ] : []),
    ["reset-check:phone:" + digest(input.phone), 20, 15],
  ]);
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
       ORDER BY (u.phone=$3) DESC, r.created_at DESC, r.id LIMIT 1`,
      [phoneDigitVariants(input.phone), digest(input.reset_token), input.phone]);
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
    await assertRateLimits([
      ...(ip ? [
        ["reset-check:phone-ip:" + digest(input.phone + "|" + ip), 5, 15] as [string, number, number],
        ["reset-check:ip:" + digest(ip), 40, 15] as [string, number, number],
      ] : []),
      ["reset-check:phone:" + digest(input.phone), 20, 15],
    ]);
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
