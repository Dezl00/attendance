-- Pinned conversations stay on top of the history list (phase 3 audit).
ALTER TABLE beyond_bot_conversations
  ADD COLUMN IF NOT EXISTS pinned boolean NOT NULL DEFAULT false;
CREATE INDEX IF NOT EXISTS beyond_bot_conversations_actor_pinned_updated_idx
  ON beyond_bot_conversations(actor, pinned DESC, updated_at DESC);
