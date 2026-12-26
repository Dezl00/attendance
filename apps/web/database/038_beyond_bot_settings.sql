CREATE TABLE IF NOT EXISTS beyond_bot_settings (
  actor uuid PRIMARY KEY REFERENCES users(id),
  dialect text NOT NULL DEFAULT 'egyptian' CHECK (dialect IN ('egyptian', 'saudi', 'fusha')),
  voice text NOT NULL DEFAULT 'female' CHECK (voice IN ('male', 'female')),
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE beyond_bot_messages ADD COLUMN IF NOT EXISTS quote text NOT NULL DEFAULT '';
