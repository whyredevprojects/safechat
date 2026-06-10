-- Phone -> Matrix identity mapping. Tiny but authoritative: this is the table to back up.
CREATE TABLE IF NOT EXISTS users (
  phone_hash      TEXT PRIMARY KEY,   -- sha256(phone_e164), used for contact discovery
  phone_e164      TEXT NOT NULL,
  matrix_user_id  TEXT NOT NULL,
  display_name    TEXT,
  created_at      INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_users_mxid ON users (matrix_user_id);

-- Short-lived OTP codes (dev: logged to console instead of SMS).
CREATE TABLE IF NOT EXISTS otp_codes (
  phone_e164  TEXT PRIMARY KEY,
  code        TEXT NOT NULL,
  expires_at  INTEGER NOT NULL,
  attempts    INTEGER NOT NULL DEFAULT 0
);
