ALTER TABLE vehicles ADD COLUMN archived_at timestamptz;
CREATE INDEX vehicles_archived ON vehicles(archived_at) WHERE archived_at IS NOT NULL;
ALTER TABLE vehicle_events DROP CONSTRAINT vehicle_events_kind_check;
ALTER TABLE vehicle_events ADD CONSTRAINT vehicle_events_kind_check
  CHECK(kind IN ('maintenance','fault','accident','oil','reading','assignment','edit','archive','restore'));
DROP VIEW vehicle_status;
CREATE VIEW vehicle_status AS
SELECT v.*, CASE WHEN km>=oil_km+oil_interval OR insurance_end<(now() AT TIME ZONE 'Asia/Riyadh')::date THEN 'late'
  WHEN km>=oil_km+oil_interval-oil_notice OR insurance_end<=(now() AT TIME ZONE 'Asia/Riyadh')::date+insurance_notice THEN 'near'
  WHEN oil_km IS NULL THEN 'unknown' ELSE 'ok' END AS state FROM vehicles v;
