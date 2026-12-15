-- Hashed 6-digit email verification codes for self-service email signup.
-- Codes expire after 10 minutes, allow max 5 failed attempts, and are single-use.
CREATE TABLE IF NOT EXISTS email_verification_codes (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  email TEXT NOT NULL,
  purpose TEXT NOT NULL DEFAULT 'signup',
  code_hash TEXT NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0,
  expires_at TEXT NOT NULL,
  consumed_at TEXT,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_email_verif_lookup
  ON email_verification_codes(email, purpose, created_at DESC);
