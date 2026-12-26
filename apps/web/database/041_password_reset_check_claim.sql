-- Atomic claim columns for the OTP code check: one request claims the
-- reset row before calling Tawked, so a concurrent twin gets an honest
-- "check in progress" instead of "wrong code" after a real change.
-- Separate from verified_at/reset_token_hash so a failed check can never
-- invalidate an already-verified token.
ALTER TABLE password_resets ADD COLUMN IF NOT EXISTS check_claim_hash text;
ALTER TABLE password_resets ADD COLUMN IF NOT EXISTS check_claimed_at timestamptz;
