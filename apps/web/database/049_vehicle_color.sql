-- Vehicle colour (Mohamed, 2026-12-28): a free-text data field shown
-- in vehicle details and edited in the add/edit forms on web and
-- iPhone. Nullable: existing vehicles have no colour until edited.
ALTER TABLE vehicles ADD COLUMN IF NOT EXISTS color text;

-- vehicle_status was created with v.*, which froze its column list;
-- recreate it so the new column is visible through the view.
DROP VIEW vehicle_status;
CREATE VIEW vehicle_status AS
SELECT v.*, CASE WHEN km>=oil_km+oil_interval OR insurance_end<(now() AT TIME ZONE 'Asia/Riyadh')::date THEN 'late'
  WHEN km>=oil_km+oil_interval-oil_notice OR insurance_end<=(now() AT TIME ZONE 'Asia/Riyadh')::date+insurance_notice THEN 'near'
  WHEN oil_km IS NULL THEN 'unknown' ELSE 'ok' END AS state FROM vehicles v;
