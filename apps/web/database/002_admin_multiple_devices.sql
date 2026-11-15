DROP INDEX single_approved_device;
DROP INDEX single_session;
CREATE UNIQUE INDEX approved_device_key ON devices(user_id,key_hash) WHERE unbound_at IS NULL;
CREATE UNIQUE INDEX active_device_session ON sessions(device_id) WHERE revoked_at IS NULL;

CREATE FUNCTION enforce_employee_device() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE account_role text;
BEGIN
 IF NEW.unbound_at IS NOT NULL THEN RETURN NEW; END IF;
 SELECT role INTO account_role FROM users WHERE id=NEW.user_id FOR UPDATE;
 IF account_role='employee' AND EXISTS (
  SELECT 1 FROM devices WHERE user_id=NEW.user_id AND unbound_at IS NULL AND id<>NEW.id
 ) THEN
  RAISE EXCEPTION 'Employee already has an approved device' USING ERRCODE='23505';
 END IF;
 RETURN NEW;
END; $$;
CREATE TRIGGER employee_device_limit BEFORE INSERT OR UPDATE OF user_id,unbound_at ON devices
 FOR EACH ROW EXECUTE FUNCTION enforce_employee_device();

CREATE FUNCTION enforce_employee_session() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE account_role text;
BEGIN
 IF NEW.revoked_at IS NOT NULL THEN RETURN NEW; END IF;
 SELECT role INTO account_role FROM users WHERE id=NEW.user_id FOR UPDATE;
 IF account_role='employee' AND EXISTS (
  SELECT 1 FROM sessions WHERE user_id=NEW.user_id AND revoked_at IS NULL AND id<>NEW.id
 ) THEN
  RAISE EXCEPTION 'Employee already has an active session' USING ERRCODE='23505';
 END IF;
 RETURN NEW;
END; $$;
CREATE TRIGGER employee_session_limit BEFORE INSERT OR UPDATE OF user_id,revoked_at ON sessions
 FOR EACH ROW EXECUTE FUNCTION enforce_employee_session();

CREATE FUNCTION reset_clients_on_employee_demotion() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW.role='employee' AND OLD.role<>'employee' THEN
  UPDATE sessions SET revoked_at=now() WHERE user_id=NEW.id AND revoked_at IS NULL;
  UPDATE devices SET unbound_at=now() WHERE user_id=NEW.id AND unbound_at IS NULL;
 END IF;
 RETURN NEW;
END; $$;
CREATE TRIGGER employee_demotion_clients AFTER UPDATE OF role ON users
 FOR EACH ROW EXECUTE FUNCTION reset_clients_on_employee_demotion();
