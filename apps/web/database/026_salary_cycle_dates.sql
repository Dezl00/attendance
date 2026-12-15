ALTER TABLE salary_records DROP CONSTRAINT salary_records_period_check;
ALTER TABLE salary_records ADD COLUMN period_end date;
UPDATE salary_records SET period_end=(period+interval '1 month - 1 day')::date;
ALTER TABLE salary_records ALTER COLUMN period_end SET NOT NULL;

ALTER TABLE salary_records ADD CHECK(period_end>=period);
