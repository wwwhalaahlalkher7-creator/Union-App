-- Stage 48 — indexes for bounded operational-data retention cleanup.
-- Additive only; no user content or academic data is changed.
CREATE INDEX IF NOT EXISTS idx_sessions_refresh_expires_at
  ON sessions(refresh_expires_at);
CREATE INDEX IF NOT EXISTS idx_eino_usage_window_started
  ON eino_usage(window_started_at);
CREATE INDEX IF NOT EXISTS idx_eino_quota_bucket_started
  ON eino_quota_usage(bucket_started_at);
CREATE INDEX IF NOT EXISTS idx_sessions_revoked_at
  ON sessions(revoked_at);
CREATE INDEX IF NOT EXISTS idx_auth_rate_limits_window_started
  ON auth_rate_limits(window_started_at);
