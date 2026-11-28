CREATE TABLE contract_expiry_alerts (
  user_id uuid NOT NULL REFERENCES users(id),
  contract_end date NOT NULL,
  admin_id uuid NOT NULL REFERENCES users(id),
  claimed_at timestamptz NOT NULL DEFAULT now(),
  sent_at timestamptz,
  PRIMARY KEY(user_id,contract_end,admin_id)
);
CREATE INDEX contract_expiry_alerts_pending ON contract_expiry_alerts(claimed_at) WHERE sent_at IS NULL;
