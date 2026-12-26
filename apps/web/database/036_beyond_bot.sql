CREATE TABLE IF NOT EXISTS beyond_bot_actions (
  id uuid PRIMARY KEY,
  actor uuid NOT NULL REFERENCES users(id),
  operations jsonb NOT NULL,
  summary text NOT NULL,
  status text NOT NULL DEFAULT 'pending',
  result jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL DEFAULT now() + interval '10 minutes',
  executed_at timestamptz
);
CREATE INDEX IF NOT EXISTS beyond_bot_actions_actor_status_idx
  ON beyond_bot_actions(actor, status, created_at DESC);
