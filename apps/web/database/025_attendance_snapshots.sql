-- Keep the medical evidence rule applicable at submission, including when policy later changes.
ALTER TABLE leave_requests DROP CONSTRAINT leave_requests_check1;
ALTER TABLE leave_requests ADD COLUMN proof_required boolean NOT NULL DEFAULT true;
ALTER TABLE leave_requests ADD CHECK(kind<>'sick' OR NOT proof_required OR attachment_data IS NOT NULL);

-- Legacy punches have no shift snapshot. Preserve their stored charged minutes and hours.
UPDATE attendance r SET schedule=(SELECT to_jsonb(w) FROM work_plan(r.user_id,r.work_day,r.in_project,r.policy_id) w)
 WHERE schedule IS NULL;
ALTER TABLE attendance ADD COLUMN raw_late_minutes int NOT NULL DEFAULT 0;
CREATE FUNCTION remember_raw_delay() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 NEW.raw_late_minutes=greatest(0,ceil(extract(epoch FROM (NEW.in_at-((NEW.work_day+coalesce((NEW.schedule->>'shift_start')::time,time '06:00')) AT TIME ZONE 'Asia/Riyadh')))/60)::int);
 RETURN NEW;
END; $$;
CREATE TRIGGER raw_delay BEFORE INSERT OR UPDATE OF in_at,schedule ON attendance FOR EACH ROW EXECUTE FUNCTION remember_raw_delay();
UPDATE attendance SET schedule=schedule;

CREATE INDEX periods_state_dates ON payroll_periods(state,starts,ends);
CREATE INDEX payroll_day ON payroll_facts(work_day,user_id);
CREATE INDEX attendance_pending_corrections ON corrections(work_day) WHERE status='review';
