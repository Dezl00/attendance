-- Phase-1 audit hardening (Beyond Bot).
-- Permissions are locked by default: a newly created permission row
-- grants read-only bot use; write/danger/Live/sensitive must be set
-- explicitly. Admins with no row are read-only in code; the owner
-- keeps full access in code so the bot cannot lock its owner out.
ALTER TABLE beyond_bot_permissions
  ALTER COLUMN can_use SET DEFAULT true,
  ALTER COLUMN can_write SET DEFAULT false,
  ALTER COLUMN can_danger SET DEFAULT false,
  ALTER COLUMN can_live SET DEFAULT false,
  ALTER COLUMN can_sensitive SET DEFAULT false;

-- Per-operation write idempotency: the claim row is inserted in the
-- same transaction as the bot-confirmed write, so a crash/retry after
-- a partial success returns the stored response instead of repeating
-- the operation (duplicate employee, duplicate mass notification).
CREATE TABLE IF NOT EXISTS beyond_bot_op_idempotency (
  actor uuid NOT NULL REFERENCES users(id),
  key text NOT NULL,
  status integer NOT NULL DEFAULT 200,
  response jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (actor, key)
);
