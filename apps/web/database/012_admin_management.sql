ALTER TABLE users ADD COLUMN deleted_at timestamptz, ADD COLUMN allow_multiple_devices boolean NOT NULL DEFAULT false;
ALTER TABLE projects ADD COLUMN deleted_at timestamptz;
CREATE OR REPLACE FUNCTION enforce_employee_device() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE limited boolean;
BEGIN
 IF NEW.unbound_at IS NOT NULL THEN RETURN NEW; END IF;
 SELECT (role='employee' AND NOT allow_multiple_devices) INTO limited FROM users WHERE id=NEW.user_id FOR UPDATE;
 IF limited AND EXISTS (
  SELECT 1 FROM devices WHERE user_id=NEW.user_id AND unbound_at IS NULL AND id<>NEW.id
 ) THEN
  RAISE EXCEPTION 'Employee already has an approved device' USING ERRCODE='23505';
 END IF;
 RETURN NEW;
END; $$;


CREATE OR REPLACE FUNCTION enforce_employee_session() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE limited boolean;
BEGIN
 IF NEW.revoked_at IS NOT NULL THEN RETURN NEW; END IF;
 SELECT (role='employee' AND NOT allow_multiple_devices) INTO limited FROM users WHERE id=NEW.user_id FOR UPDATE;
 IF limited AND EXISTS (
  SELECT 1 FROM sessions WHERE user_id=NEW.user_id AND revoked_at IS NULL AND id<>NEW.id
 ) THEN
  RAISE EXCEPTION 'Employee already has an active session' USING ERRCODE='23505';
 END IF;
 RETURN NEW;
END; $$;
