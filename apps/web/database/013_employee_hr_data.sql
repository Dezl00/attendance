ALTER TABLE users
  ADD COLUMN IF NOT EXISTS personal_email text,
  ADD COLUMN IF NOT EXISTS department text,
  ADD COLUMN IF NOT EXISTS job_title text,
  ADD COLUMN IF NOT EXISTS bank_account text,
  ADD COLUMN IF NOT EXISTS nationality text,
  ADD COLUMN IF NOT EXISTS national_id text,
  ADD COLUMN IF NOT EXISTS residence_expiry text,
  ADD COLUMN IF NOT EXISTS passport_number text,
  ADD COLUMN IF NOT EXISTS passport_expiry text,
  ADD COLUMN IF NOT EXISTS gender text,
  ADD COLUMN IF NOT EXISTS birth_date text,
  ADD COLUMN IF NOT EXISTS residency_status text,
  ADD COLUMN IF NOT EXISTS marital_status text,
  ADD COLUMN IF NOT EXISTS address_street text,
  ADD COLUMN IF NOT EXISTS address_country text,
  ADD COLUMN IF NOT EXISTS address_city text,
  ADD COLUMN IF NOT EXISTS address_state text,
  ADD COLUMN IF NOT EXISTS address_postal_code text,
  ADD COLUMN IF NOT EXISTS contract_reference text,
  ADD COLUMN IF NOT EXISTS contract_start text,
  ADD COLUMN IF NOT EXISTS contract_end text,
  ADD COLUMN IF NOT EXISTS contract_type text,
  ADD COLUMN IF NOT EXISTS insurance_document_no text,
  ADD COLUMN IF NOT EXISTS insurance_expiry text,
  ADD COLUMN IF NOT EXISTS account_ready boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS contract_file_name text,
  ADD COLUMN IF NOT EXISTS contract_file_type text,
  ADD COLUMN IF NOT EXISTS contract_file_data text;

CREATE SEQUENCE IF NOT EXISTS internal_employee_number_seq;
SELECT setval('internal_employee_number_seq', GREATEST(1, COALESCE((
  SELECT max(employee_no::bigint) + 1 FROM users WHERE employee_no ~ '^[0-9]+$'
), 1)), false);
UPDATE users SET change_required=false WHERE change_required;
ALTER TABLE users ALTER COLUMN change_required SET DEFAULT false;
ALTER TABLE users ALTER COLUMN phone DROP NOT NULL;
