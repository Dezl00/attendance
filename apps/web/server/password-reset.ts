import { randomUUID } from "node:crypto";
import { z } from "zod";
import { audit, digest, one, Problem, requireThat, store } from "./db";
import { hashPassword, passwordInput, phoneInput } from "./identity";

// Forgot-password by SMS OTP (Tawked Verify). Public routes, iPhone first.
// The Tawked application key lives only in the TAWKED_API_KEY env var.
const TAWKED_BASE = "https://tawked.com/v1";
const RESET_TTL_MINUTES = 10;

export const resetRequestSchema = z.object({
  phone: phoneInput,
  locale: z.enum(["ar", "en"]).optional(),
});
export const resetConfirmSchema = z.object({
  phone: phoneInput,
  code: z.string().trim().regex(/^\d{4,8}$/),
  password: passwordInput,
});

// Stored numbers may carry any Saudi format; match them all against the
// canonical +9665 form the app sends.
function phoneVariants(phone: string): string[] {
  if (!phone.startsWith("+9665")) return [phone];
  const local = phone.slice(4);
  return [phone, "966" + local, "0" + local, local];
}

const ipOf = (r: Request) =>
  process.env.TRUST_PROXY === "1"
    ? (r.headers.get("x-real-ip") ?? r.headers.get("x-forwarded-for")?.split(",")[0] ?? "").trim().slice(0, 70)
    : "";

async function rateLimit(key: string, max: number) {
  const db = await store();
  const limit = await one(db, `INSERT INTO login_limits VALUES($1,1,now()) ON CONFLICT(key) DO UPDATE SET
    attempts=CASE WHEN login_limits.since<now()-interval '15 minutes' THEN 1 ELSE login_limits.attempts+1 END,
    since=CASE WHEN login_limits.since<now()-interval '15 minutes' THEN now() ELSE login_limits.since END RETURNING attempts`, [key]);
  requireThat(limit.attempts <= max, 429, "rate_limited");
}

async function tawked(path: string, body: Record<string, unknown>, idempotency = false) {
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
        ...(idempotency ? { "Idempotency-Key": randomUUID() } : {}),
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

// Always answers the same generic success so the route never reveals
// whether a phone number is registered.
export async function requestPasswordReset(req: Request, input: z.infer<typeof resetRequestSchema>) {
  const ip = ipOf(req);
  await rateLimit("reset:phone:" + digest(input.phone), 3);
  if (ip) await rateLimit("reset:ip:" + digest(ip), 20);
  const db = await store();
  const user = await one(db,
    "SELECT id FROM users WHERE phone=ANY($1::text[]) AND deleted_at IS NULL AND account_ready AND active",
    [phoneVariants(input.phone)]);
  if (user) {
    const started = await tawked("/verify/start",
      { to: input.phone, lang: input.locale === "en" ? "en" : "ar" }, true);
    const verificationId = typeof started?.id === "string" ? started.id : null;
    if (verificationId) {
      await db.query(
        `INSERT INTO password_resets(id,user_id,verification_id,expires_at)
         VALUES($1,$2,$3,now()+($4||' minutes')::interval)`,
        [randomUUID(), user.id, verificationId, String(RESET_TTL_MINUTES)]);
      await audit(db, user.id, "password_reset_requested", user.id, { ip });
    }
  }
  return { ok: true };
}

export async function confirmPasswordReset(req: Request, input: z.infer<typeof resetConfirmSchema>) {
  const ip = ipOf(req);
  await rateLimit("reset-check:phone:" + digest(input.phone), 10);
  if (ip) await rateLimit("reset-check:ip:" + digest(ip), 40);
  const db = await store();
  const reset = await one(db,
    `SELECT r.id, r.verification_id, r.user_id FROM password_resets r
     JOIN users u ON u.id=r.user_id
     WHERE u.phone=ANY($1::text[]) AND u.deleted_at IS NULL AND u.account_ready AND u.active
       AND r.used_at IS NULL AND r.expires_at>now()
     ORDER BY r.created_at DESC LIMIT 1`,
    [phoneVariants(input.phone)]);
  requireThat(reset, 422, "invalid_code");
  const checked = await tawked("/verify/check",
    { id: reset.verification_id, code: input.code });
  requireThat(checked, 503, "service_unavailable");
  const status = String(checked.status ?? "");
  if (checked.verified !== true && status !== "verified") {
    if (status === "expired") throw new Problem(422, "code_expired");
    if (status === "too_many_attempts") throw new Problem(429, "too_many_attempts");
    throw new Problem(422, "invalid_code");
  }
  const passwordHash = await hashPassword(input.password);
  await db.transaction(async tx => {
    const claimed = await one(tx,
      "UPDATE password_resets SET used_at=now() WHERE id=$1 AND used_at IS NULL AND expires_at>now() RETURNING user_id",
      [reset.id]);
    requireThat(claimed, 422, "invalid_code");
    await tx.query(
      "UPDATE users SET password_hash=$2,change_required=false WHERE id=$1 AND active AND deleted_at IS NULL",
      [reset.user_id, passwordHash]);
    await tx.query(
      "UPDATE sessions SET revoked_at=now() WHERE user_id=$1 AND revoked_at IS NULL",
      [reset.user_id]);
    await tx.query(
      "UPDATE devices SET quick_hash=NULL,quick_password_version=NULL WHERE user_id=$1",
      [reset.user_id]);
    await tx.query(
      "UPDATE password_resets SET used_at=now() WHERE user_id=$1 AND used_at IS NULL",
      [reset.user_id]);
    await audit(tx, reset.user_id, "password_reset_otp", reset.user_id, { ip });
  });
  return { ok: true };
}
