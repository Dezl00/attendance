-- Ramadan mode flags, controlled by the owner only from settings.
CREATE TABLE IF NOT EXISTS app_settings (
  id integer PRIMARY KEY CHECK (id = 1),
  ramadan_icon boolean NOT NULL DEFAULT false,
  ramadan_splash boolean NOT NULL DEFAULT false
);
INSERT INTO app_settings(id) VALUES (1) ON CONFLICT (id) DO NOTHING;
