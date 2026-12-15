ALTER TABLE policies
 ADD COLUMN ordinary_enabled boolean NOT NULL DEFAULT true, ADD COLUMN sick_enabled boolean NOT NULL DEFAULT true, ADD COLUMN sick_proof boolean NOT NULL DEFAULT true,
 ADD COLUMN late_mode text NOT NULL DEFAULT 'full' CHECK(late_mode IN ('full','excess')),
 ADD COLUMN break_mode text NOT NULL DEFAULT 'duration' CHECK(break_mode IN ('none','duration','window')),
 ADD COLUMN break_minutes int NOT NULL DEFAULT 60,
 ADD COLUMN break_threshold int NOT NULL DEFAULT 240,
 ADD COLUMN break_start text NOT NULL DEFAULT '12:00',
 ADD COLUMN break_end text NOT NULL DEFAULT '13:00',
 ADD COLUMN payroll_day int NOT NULL DEFAULT 1 CHECK(payroll_day BETWEEN 1 AND 31),
 ADD COLUMN week_start int NOT NULL DEFAULT 6,
 ADD COLUMN days_off int[] NOT NULL DEFAULT '{5}',
 ADD COLUMN overtime_min int NOT NULL DEFAULT 0,
 ADD COLUMN overtime_step int NOT NULL DEFAULT 1,
 ADD COLUMN count_early boolean NOT NULL DEFAULT false,
 ADD COLUMN absence_delay int NOT NULL DEFAULT 0;

ALTER TABLE users ADD COLUMN hired_on date, ADD COLUMN left_on date;
CREATE TABLE employee_eligibility(
 user_id uuid REFERENCES users, since date NOT NULL, eligible boolean NOT NULL,
 PRIMARY KEY(user_id,since)
);
INSERT INTO employee_eligibility SELECT id,date '0001-01-01',
 role='employee' AND active AND attendance_enabled AND deleted_at IS NULL FROM users;
CREATE FUNCTION log_eligibility() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 INSERT INTO employee_eligibility VALUES(NEW.id,
 CASE WHEN TG_OP='INSERT' THEN date '0001-01-01' ELSE (now() AT TIME ZONE 'Asia/Riyadh')::date END,
 NEW.role='employee' AND NEW.active AND NEW.attendance_enabled AND NEW.deleted_at IS NULL)
 ON CONFLICT(user_id,since) DO UPDATE SET eligible=excluded.eligible;
 RETURN NEW;
END; $$;
CREATE TRIGGER eligibility_changed AFTER INSERT OR UPDATE OF active,attendance_enabled,role,deleted_at ON users FOR EACH ROW EXECUTE FUNCTION log_eligibility();

CREATE TABLE project_assignments(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),user_id uuid NOT NULL REFERENCES users,
 project_id uuid NOT NULL REFERENCES projects,starts date NOT NULL,ends date,days_off int[],
 CHECK(ends IS NULL OR ends>=starts), UNIQUE(user_id,starts)
);
CREATE TABLE work_holidays(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), title text NOT NULL,starts date NOT NULL,ends date NOT NULL,
 project_id uuid REFERENCES projects, CHECK(ends>=starts)
);
CREATE INDEX holiday_dates ON work_holidays(starts,ends);
CREATE INDEX approved_leave_dates ON leave_requests(user_id,start_day,end_day) WHERE status='approved';
CREATE TABLE site_rules(
 project_id uuid NOT NULL REFERENCES projects, since date NOT NULL,
 start_time time NOT NULL,end_time time NOT NULL,break_rules jsonb,days_off int[],
 PRIMARY KEY(project_id,since)
);
INSERT INTO site_rules(project_id,since,start_time,end_time) SELECT id,date '0001-01-01',start_time,end_time FROM projects;
CREATE FUNCTION capture_shift() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 INSERT INTO site_rules(project_id,since,start_time,end_time,break_rules,days_off)
 SELECT NEW.id,CASE WHEN TG_OP='INSERT' THEN date '0001-01-01' ELSE (now() AT TIME ZONE 'Asia/Riyadh')::date END,
 NEW.start_time,NEW.end_time,s.break_rules,s.days_off FROM (SELECT 1) seed
 LEFT JOIN LATERAL (SELECT * FROM site_rules WHERE project_id=NEW.id ORDER BY since DESC LIMIT 1) s ON true
 ON CONFLICT(project_id,since) DO UPDATE SET start_time=excluded.start_time,end_time=excluded.end_time;
 RETURN NEW;
END; $$;
CREATE TRIGGER site_shift_changed AFTER INSERT OR UPDATE OF start_time,end_time ON projects FOR EACH ROW EXECUTE FUNCTION capture_shift();
ALTER TABLE attendance ADD COLUMN schedule jsonb, ADD COLUMN auto_closed boolean NOT NULL DEFAULT false;
UPDATE attendance r SET auto_closed=true WHERE EXISTS(SELECT 1 FROM audit a WHERE a.action='attendance_auto_checked_out' AND a.subject=r.id::text);
ALTER TABLE corrections ADD COLUMN before_in timestamptz,ADD COLUMN before_out timestamptz,ADD COLUMN after_in timestamptz,ADD COLUMN after_out timestamptz;
ALTER TABLE adjustments ADD COLUMN superseded boolean NOT NULL DEFAULT false;
CREATE INDEX adjustment_record_state ON adjustments(record_id,kind,status);
CREATE INDEX event_user_review ON events(user_id,client_at) WHERE status='review';

CREATE TABLE payroll_periods(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), starts date NOT NULL, ends date NOT NULL,
 state text NOT NULL CHECK(state IN ('review','closed','reopened')),
 actor uuid NOT NULL REFERENCES users, reason text NOT NULL, changed_at timestamptz NOT NULL DEFAULT now(),
 CHECK(ends>=starts)
);
CREATE TABLE payroll_facts(
 period_id uuid NOT NULL REFERENCES payroll_periods, work_day date NOT NULL,user_id uuid NOT NULL REFERENCES users,
 payload jsonb NOT NULL,PRIMARY KEY(period_id,work_day,user_id)
);
CREATE TRIGGER immutable_payroll_facts BEFORE UPDATE OR DELETE ON payroll_facts FOR EACH ROW EXECUTE FUNCTION reject_mutation();
CREATE TABLE saved_reports(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), actor uuid NOT NULL REFERENCES users,
 name text NOT NULL, parameters jsonb NOT NULL, UNIQUE(actor,name)
);

CREATE FUNCTION work_plan(uid uuid,wd date,site uuid,pid bigint)
RETURNS TABLE(assigned uuid,shift_start text,shift_end text,break_rules jsonb,rest boolean,leave_type text,holiday text,delay_minutes int)
LANGUAGE sql STABLE AS $$
 SELECT a.project_id,coalesce(s.start_time,time '06:00')::text,coalesce(s.end_time,time '15:00')::text,
 s.break_rules,
 (h.title IS NOT NULL OR (x.kind IS DISTINCT FROM 'friday_work' AND extract(dow from wd)::int=ANY(coalesce(a.days_off,s.days_off,p.days_off)))),
 coalesce(l.kind,CASE WHEN x.kind='leave' THEN 'manual_leave' END),h.title,p.absence_delay
 FROM policies p
 LEFT JOIN project_assignments a ON a.user_id=uid AND wd BETWEEN a.starts AND coalesce(a.ends,'infinity'::date)
 LEFT JOIN LATERAL (SELECT * FROM site_rules v WHERE v.project_id=coalesce(site,a.project_id) AND v.since<=wd ORDER BY v.since DESC LIMIT 1) s ON true
 LEFT JOIN exceptions x ON x.user_id=uid AND x.work_day=wd
 LEFT JOIN LATERAL (SELECT kind FROM leave_requests WHERE user_id=uid AND status='approved' AND wd BETWEEN start_day AND end_day ORDER BY created_at DESC LIMIT 1) l ON true
 LEFT JOIN LATERAL (SELECT title FROM work_holidays WHERE wd BETWEEN starts AND ends AND (project_id IS NULL OR project_id=coalesce(site,a.project_id)) ORDER BY project_id NULLS LAST,starts LIMIT 1) h ON true
 WHERE p.id=pid
$$;
