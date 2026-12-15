-- Anonymous, privacy-redacted client crash & error diagnostics (30-day retention).
-- Intentionally contains NO user_id, email, IP address, or personal content.
CREATE TABLE IF NOT EXISTS client_error_logs (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  level TEXT NOT NULL,
  category TEXT NOT NULL,
  message TEXT NOT NULL,
  detail TEXT NOT NULL DEFAULT '',
  platform TEXT NOT NULL DEFAULT '',
  app_version TEXT NOT NULL DEFAULT '',
  mode TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_client_error_logs_created_at
  ON client_error_logs(created_at DESC);
