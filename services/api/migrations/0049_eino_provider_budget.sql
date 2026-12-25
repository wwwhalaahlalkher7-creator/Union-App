-- Optional per-provider daily request caps. Only aggregate operational counters
-- are stored; no student identity, prompt, response, or API key is recorded.
CREATE TABLE IF NOT EXISTS eino_provider_budget_usage (
  bucket_day TEXT NOT NULL,
  provider TEXT NOT NULL,
  capability TEXT NOT NULL,
  request_count INTEGER NOT NULL DEFAULT 0 CHECK (request_count >= 0),
  updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (bucket_day, provider, capability)
);
CREATE INDEX IF NOT EXISTS idx_eino_provider_budget_day
  ON eino_provider_budget_usage(bucket_day, provider);
