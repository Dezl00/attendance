-- Beyond Bot audit hardening (server only).
-- NOTE: there is no company/tenant column anywhere in this schema, so
-- per-company isolation cannot be enforced until a tenant model exists.
-- Key health is keyed by a SHA-256 fingerprint of the key, never the key.

CREATE TABLE IF NOT EXISTS beyond_bot_key_health (
  key_fingerprint text NOT NULL,
  scope text NOT NULL CHECK (scope IN ('text','tts','live','auth')),
  cooldown_until timestamptz,
  last_status integer,
  last_error text NOT NULL DEFAULT '',
  failures integer NOT NULL DEFAULT 0,
  last_success_at timestamptz,
  last_failure_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (key_fingerprint, scope)
);

CREATE TABLE IF NOT EXISTS beyond_bot_global_settings (
  id integer PRIMARY KEY CHECK (id = 1),
  enabled boolean NOT NULL DEFAULT true,
  daily_gemini_cap integer,
  updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO beyond_bot_global_settings(id) VALUES (1) ON CONFLICT (id) DO NOTHING;

-- Separate bot permission. No row = current behaviour (any admin/owner),
-- so existing admins keep working; a row can narrow or revoke access.
CREATE TABLE IF NOT EXISTS beyond_bot_permissions (
  actor uuid PRIMARY KEY REFERENCES users(id),
  can_use boolean NOT NULL DEFAULT true,
  can_write boolean NOT NULL DEFAULT true,
  can_danger boolean NOT NULL DEFAULT true,
  can_live boolean NOT NULL DEFAULT true,
  can_sensitive boolean NOT NULL DEFAULT true,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS beyond_bot_usage (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  actor uuid REFERENCES users(id),
  kind text NOT NULL,
  scope text NOT NULL DEFAULT 'text',
  model text NOT NULL DEFAULT '',
  key_fingerprint text NOT NULL DEFAULT '',
  prompt_tokens integer,
  candidates_tokens integer,
  total_tokens integer,
  cached_tokens integer,
  thoughts_tokens integer,
  estimated boolean NOT NULL DEFAULT false,
  ok boolean NOT NULL DEFAULT true,
  http_status integer,
  duration_ms integer,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS beyond_bot_usage_created_idx
  ON beyond_bot_usage(created_at DESC);
CREATE INDEX IF NOT EXISTS beyond_bot_usage_actor_created_idx
  ON beyond_bot_usage(actor, created_at DESC);

-- Atomic rate-limit buckets (one row per actor/bucket/hour).
CREATE TABLE IF NOT EXISTS beyond_bot_rate (
  actor uuid NOT NULL REFERENCES users(id),
  bucket text NOT NULL,
  window_start timestamptz NOT NULL,
  n integer NOT NULL DEFAULT 0,
  PRIMARY KEY (actor, bucket, window_start)
);

ALTER TABLE beyond_bot_actions
  ADD COLUMN IF NOT EXISTS state_fingerprint text,
  ADD COLUMN IF NOT EXISTS danger boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS idempotency_key text,
  ADD COLUMN IF NOT EXISTS executing_started_at timestamptz,
  ADD COLUMN IF NOT EXISTS attempt integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS progress jsonb NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS title text,
  ADD COLUMN IF NOT EXISTS details jsonb;
CREATE UNIQUE INDEX IF NOT EXISTS beyond_bot_actions_actor_idempotency_idx
  ON beyond_bot_actions(actor, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

-- Saved «كمل» continuation: exact offset/total per conversation.
CREATE TABLE IF NOT EXISTS beyond_bot_continuations (
  actor uuid NOT NULL REFERENCES users(id),
  conversation_id uuid NOT NULL,
  kind text NOT NULL,
  fingerprint text NOT NULL DEFAULT '',
  next_offset integer NOT NULL DEFAULT 0,
  total integer NOT NULL DEFAULT 0,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (actor, conversation_id, kind)
);

-- Stable per-conversation message sequence (created_at ties are unsafe
-- for edit/delete/cursor logic).
ALTER TABLE beyond_bot_conversations
  ADD COLUMN IF NOT EXISTS next_message_seq bigint NOT NULL DEFAULT 1;
ALTER TABLE beyond_bot_messages
  ADD COLUMN IF NOT EXISTS seq bigint;
WITH numbered AS (
  SELECT id, row_number() OVER (PARTITION BY conversation_id ORDER BY created_at, id) AS rn
  FROM beyond_bot_messages
)
UPDATE beyond_bot_messages m SET seq = numbered.rn
FROM numbered WHERE numbered.id = m.id AND m.seq IS NULL;
UPDATE beyond_bot_conversations c SET next_message_seq = COALESCE(
  (SELECT max(m.seq) + 1 FROM beyond_bot_messages m WHERE m.conversation_id = c.id), 1);
CREATE UNIQUE INDEX IF NOT EXISTS beyond_bot_messages_conversation_seq_idx
  ON beyond_bot_messages(conversation_id, seq);
