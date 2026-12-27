-- Phase 3 audit: indexes for the hot lookups and lists that had
-- none. Authentication joins devices by key_hash alone; the
-- existing (user_id, key_hash) index cannot serve that.
CREATE INDEX IF NOT EXISTS devices_key_hash_live_idx
  ON devices(key_hash) WHERE unbound_at IS NULL;
CREATE INDEX IF NOT EXISTS sessions_user_created_idx
  ON sessions(user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS events_user_client_idx
  ON events(user_id, client_at DESC);
CREATE INDEX IF NOT EXISTS corrections_user_created_idx
  ON corrections(user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS adjustments_user_created_idx
  ON adjustments(user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS audit_subject_id_idx
  ON audit(subject, id DESC);
CREATE INDEX IF NOT EXISTS audit_actor_id_idx
  ON audit(actor, id DESC);
CREATE INDEX IF NOT EXISTS projects_active_name_idx
  ON projects(name, id) WHERE deleted_at IS NULL AND active;
