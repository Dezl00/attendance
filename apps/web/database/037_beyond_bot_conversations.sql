CREATE TABLE IF NOT EXISTS beyond_bot_conversations (
  id uuid PRIMARY KEY,
  actor uuid NOT NULL REFERENCES users(id),
  title text NOT NULL DEFAULT '',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS beyond_bot_conversations_actor_updated_idx
  ON beyond_bot_conversations(actor, updated_at DESC);
CREATE TABLE IF NOT EXISTS beyond_bot_messages (
  id uuid PRIMARY KEY,
  conversation_id uuid NOT NULL REFERENCES beyond_bot_conversations(id) ON DELETE CASCADE,
  role text NOT NULL CHECK (role IN ('user', 'model')),
  text text NOT NULL DEFAULT '',
  source text NOT NULL DEFAULT '',
  cards jsonb NOT NULL DEFAULT '[]'::jsonb,
  confirmation jsonb,
  pdf jsonb,
  options jsonb NOT NULL DEFAULT '[]'::jsonb,
  voice_seconds integer,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS beyond_bot_messages_conversation_created_idx
  ON beyond_bot_messages(conversation_id, created_at ASC);
