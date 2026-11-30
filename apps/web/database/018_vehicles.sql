CREATE TABLE vehicles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  make text NOT NULL, model text NOT NULL, plate text NOT NULL UNIQUE, vin text NOT NULL UNIQUE,
  assignee uuid REFERENCES users(id), insurer text NOT NULL, insurance_end date NOT NULL,
  oil_interval integer NOT NULL CHECK(oil_interval>0), oil_km integer CHECK(oil_km>=0),
  km integer NOT NULL DEFAULT 0 CHECK(km>=0), reading_due date NOT NULL,
  oil_notice integer NOT NULL DEFAULT 200 CHECK(oil_notice>=0), insurance_notice integer NOT NULL DEFAULT 30 CHECK(insurance_notice>=0),
  contract text, contract_type text, contract_name text,
  CHECK(oil_km IS NULL OR km>=oil_km)
);
CREATE INDEX vehicles_assignee ON vehicles(assignee) WHERE assignee IS NOT NULL;
CREATE INDEX vehicles_insurance ON vehicles(insurance_end);
CREATE INDEX vehicles_due ON vehicles(reading_due) WHERE assignee IS NOT NULL;
CREATE TABLE vehicle_events (
  id uuid PRIMARY KEY, vehicle uuid NOT NULL REFERENCES vehicles(id), actor uuid NOT NULL REFERENCES users(id),
  kind text NOT NULL CHECK(kind IN ('maintenance','fault','accident','oil','reading','assignment')),
  details jsonb NOT NULL, status text NOT NULL DEFAULT 'open', response text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX vehicle_events_history ON vehicle_events(vehicle,created_at DESC);
CREATE TABLE vehicle_files (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), event uuid NOT NULL REFERENCES vehicle_events(id),
  name text NOT NULL, mime text NOT NULL, asset text NOT NULL
);
CREATE INDEX vehicle_files_event ON vehicle_files(event);
CREATE TABLE vehicle_alerts (
  vehicle uuid NOT NULL REFERENCES vehicles(id), recipient uuid NOT NULL REFERENCES users(id),
  reason text NOT NULL, cycle text NOT NULL, PRIMARY KEY(vehicle,recipient,reason,cycle)
);
CREATE VIEW vehicle_status AS
SELECT v.*, CASE WHEN km>=oil_km+oil_interval OR insurance_end<(now() AT TIME ZONE 'Asia/Riyadh')::date THEN 'late'
  WHEN km>=oil_km+oil_interval-oil_notice OR insurance_end<=(now() AT TIME ZONE 'Asia/Riyadh')::date+insurance_notice THEN 'near'
  WHEN oil_km IS NULL THEN 'unknown' ELSE 'ok' END AS state FROM vehicles v;
