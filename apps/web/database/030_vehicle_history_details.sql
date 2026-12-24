ALTER TABLE vehicle_events ADD COLUMN reviewed_by uuid REFERENCES users(id);
ALTER TABLE vehicle_events ADD COLUMN reviewed_at timestamptz;
ALTER TABLE vehicle_events DROP CONSTRAINT vehicle_events_kind_check;
ALTER TABLE vehicle_events ADD CONSTRAINT vehicle_events_kind_check
  CHECK(kind IN ('maintenance','fault','accident','oil','reading','assignment','edit','archive','restore','created','settings'));
