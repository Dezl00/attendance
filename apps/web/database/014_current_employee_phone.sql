CREATE UNIQUE INDEX users_current_phone_idx ON users (phone) WHERE deleted_at IS NULL;
ALTER TABLE users DROP CONSTRAINT users_phone_key;
