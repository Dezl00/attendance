-- Phase 2 audit hardening
-- Granular admin permissions: one row per admin holding the scopes the
-- owner granted. The owner always has every scope in code and needs no
-- row, so the owner can never be locked out by this table. Admins that
-- already exist keep full access through the seed below and the owner
-- can then restrict them. A newly created admin with no row has no
-- admin scopes until the owner grants some.
CREATE TABLE IF NOT EXISTS admin_permissions (
  user_id uuid PRIMARY KEY REFERENCES users(id),
  scopes text[] NOT NULL DEFAULT '{}',
  updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO admin_permissions(user_id, scopes)
SELECT id, ARRAY['dashboard','people','reviews','salaries','projects',
  'vehicles','reports','planning','policy','notifications','audit']
FROM users WHERE role='admin' AND deleted_at IS NULL
ON CONFLICT (user_id) DO NOTHING;
-- Real session expiry: existing sessions were issued for 100 years.
-- Cap every live session at 30 days from now. Active users are renewed
-- on use by the sliding renewal in authenticate, so nobody active is
-- kicked out by this cap.
UPDATE sessions SET expires_at=LEAST(expires_at, now()+interval '30 days')
WHERE revoked_at IS NULL;
CREATE INDEX IF NOT EXISTS sessions_live_expiry_idx
  ON sessions(expires_at) WHERE revoked_at IS NULL;
