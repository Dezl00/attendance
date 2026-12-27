-- Phase 7 audit (mediums): write rate limits, chat-send idempotency,
-- server-tracked Live key mints, and orphan-proof bot conversation
-- state. Migrations 032-035 name employees in this public repo; they
-- are already applied and checksum-verified, so rewriting them would
-- break every deployed database and would not erase git history.
-- They are left untouched deliberately; no new migration names a person.

-- Authenticated write rate limit: one atomic upsert-increment per
-- actor/bucket/hour, checked before the write transaction opens.
CREATE TABLE IF NOT EXISTS write_rate_limits (
  actor uuid NOT NULL REFERENCES users(id),
  bucket text NOT NULL,
  window_start timestamptz NOT NULL,
  n integer NOT NULL DEFAULT 0,
  PRIMARY KEY (actor, bucket, window_start)
);

-- Chat-send idempotency: a retried send (lost response, double tap)
-- with the same client key returns the stored reply instead of
-- saving the user message twice and spending a second Gemini round.
-- The stored response never carries audio bytes.
CREATE TABLE IF NOT EXISTS beyond_bot_chat_idempotency (
  actor uuid NOT NULL REFERENCES users(id),
  key text NOT NULL,
  conversation_id uuid,
  response jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (actor, key)
);

-- The last Live key minted for each actor, tracked on the server so a
-- retry can ask to skip "my last key" without the client naming (and
-- thereby probing or forcing) a key index.
CREATE TABLE IF NOT EXISTS beyond_bot_live_mints (
  actor uuid PRIMARY KEY REFERENCES users(id),
  key_index integer NOT NULL,
  minted_at timestamptz NOT NULL DEFAULT now()
);

-- Deleting a conversation used to orphan its state/continuation rows
-- (no foreign key). Clean existing orphans, then cascade forever.
DELETE FROM beyond_bot_conversation_state s
 WHERE NOT EXISTS (SELECT 1 FROM beyond_bot_conversations c
                    WHERE c.id = s.conversation_id);
DELETE FROM beyond_bot_continuations s
 WHERE NOT EXISTS (SELECT 1 FROM beyond_bot_conversations c
                    WHERE c.id = s.conversation_id);
ALTER TABLE beyond_bot_conversation_state
  ADD CONSTRAINT beyond_bot_conversation_state_conversation_fk
  FOREIGN KEY (conversation_id) REFERENCES beyond_bot_conversations(id)
  ON DELETE CASCADE;
ALTER TABLE beyond_bot_continuations
  ADD CONSTRAINT beyond_bot_continuations_conversation_fk
  FOREIGN KEY (conversation_id) REFERENCES beyond_bot_conversations(id)
  ON DELETE CASCADE;

-- Overlap and inbox lookups that scanned.
CREATE INDEX IF NOT EXISTS leave_requests_user_range_idx
  ON leave_requests(user_id, start_day, end_day);
CREATE INDEX IF NOT EXISTS corrections_user_day_idx
  ON corrections(user_id, work_day);
CREATE INDEX IF NOT EXISTS notifications_recipient_created_idx
  ON notifications(recipient_id, created_at DESC);
CREATE INDEX IF NOT EXISTS sessions_expires_idx
  ON sessions(expires_at) WHERE revoked_at IS NULL;
CREATE INDEX IF NOT EXISTS vehicles_assignee_idx
  ON vehicles(assignee) WHERE archived_at IS NULL;

-- A project holiday only counted when the employee punched in at
-- that project (site = in_project): an absent employee has no
-- in_project, so his project's holiday never applied and he was
-- counted absent on a project day off. With no assignment table,
-- the employee's most recent punch-in project (within 90 days) is
-- his project for holiday purposes.
CREATE OR REPLACE FUNCTION work_plan(uid uuid,wd date,site uuid,pid bigint)
RETURNS TABLE(assigned uuid,shift_start text,shift_end text,break_rules jsonb,rest boolean,leave_type text,holiday text,delay_minutes int)
LANGUAGE sql STABLE AS $$
 SELECT NULL::uuid,coalesce(s.start_time,time '06:00')::text,coalesce(s.end_time,time '15:00')::text,
 s.break_rules,
 (h.title IS NOT NULL OR (x.kind IS DISTINCT FROM 'friday_work' AND extract(dow from wd)::int=ANY(coalesce(s.days_off,p.days_off)))),
 coalesce(l.kind,CASE WHEN x.kind='leave' THEN 'manual_leave' END),h.title,p.absence_delay
 FROM policies p
 LEFT JOIN LATERAL (SELECT coalesce(site,(
   SELECT r.in_project FROM attendance r
    WHERE r.user_id=uid AND r.in_project IS NOT NULL
      AND r.work_day<=wd AND r.work_day>wd-90
    ORDER BY r.work_day DESC LIMIT 1)) AS project_id) eff ON true
 LEFT JOIN LATERAL (SELECT * FROM site_rules v WHERE v.project_id=site AND v.since<=wd ORDER BY v.since DESC LIMIT 1) s ON true
 LEFT JOIN exceptions x ON x.user_id=uid AND x.work_day=wd
 LEFT JOIN LATERAL (SELECT kind FROM leave_requests WHERE user_id=uid AND status='approved' AND wd BETWEEN start_day AND end_day ORDER BY created_at DESC LIMIT 1) l ON true
 LEFT JOIN LATERAL (SELECT title FROM work_holidays WHERE wd BETWEEN starts AND ends AND (project_id IS NULL OR project_id=eff.project_id) ORDER BY project_id NULLS LAST,starts LIMIT 1) h ON true
 WHERE p.id=pid
$$;

-- Atomic daily Gemini ceiling: one counter row per Riyadh day,
-- incremented BEFORE the call so parallel requests cannot all pass
-- a count-then-act check, and a metering failure fails closed.
CREATE TABLE IF NOT EXISTS beyond_bot_daily_cap (
  day date PRIMARY KEY,
  n integer NOT NULL DEFAULT 0
);
