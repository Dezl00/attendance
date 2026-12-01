ALTER TABLE events ADD CONSTRAINT offline_events_settled CHECK (NOT offline OR status <> 'review');
