ALTER TABLE password_resets ADD COLUMN IF NOT EXISTS verified_at timestamptz;
ALTER TABLE password_resets ADD COLUMN IF NOT EXISTS reset_token_hash text;
ALTER TABLE password_resets ADD COLUMN IF NOT EXISTS token_expires_at timestamptz;
CREATE INDEX IF NOT EXISTS password_resets_token_idx
  ON password_resets(reset_token_hash) WHERE reset_token_hash IS NOT NULL;
