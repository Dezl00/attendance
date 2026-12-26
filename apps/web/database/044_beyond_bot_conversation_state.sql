-- Explicit Beyond Bot conversation state (server only): the last employee
-- group/filter, last single employee and last project per conversation,
-- so follow-ups resolve against saved state instead of re-guessing from
-- raw history text.
CREATE TABLE IF NOT EXISTS beyond_bot_conversation_state (
  actor uuid NOT NULL REFERENCES users(id),
  conversation_id uuid NOT NULL,
  state jsonb NOT NULL DEFAULT '{}'::jsonb,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (actor, conversation_id)
);
