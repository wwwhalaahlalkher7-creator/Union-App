PRAGMA foreign_keys = ON;

-- Durable, per-student Eino generations. Payloads contain only the already
-- authorized prompt/context assembled by the Worker and are never client-readable.
CREATE TABLE IF NOT EXISTS eino_generation_jobs (
  id TEXT PRIMARY KEY,
  student_id TEXT NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  conversation_id TEXT NOT NULL REFERENCES eino_conversations(id) ON DELETE CASCADE,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','running','completed','failed')),
  payload_json TEXT NOT NULL,
  result_json TEXT,
  error_code TEXT,
  attempts INTEGER NOT NULL DEFAULT 0,
  lease_until TEXT,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  started_at TEXT,
  completed_at TEXT,
  updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS idx_eino_jobs_pending ON eino_generation_jobs(status, created_at);
CREATE INDEX IF NOT EXISTS idx_eino_jobs_student ON eino_generation_jobs(student_id, created_at DESC);
ALTER TABLE eino_generation_jobs ADD COLUMN client_request_id TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS idx_eino_jobs_client_request
  ON eino_generation_jobs(student_id, client_request_id) WHERE client_request_id IS NOT NULL;
ALTER TABLE eino_generation_jobs ADD COLUMN completion_push_attempts INTEGER NOT NULL DEFAULT 0;
ALTER TABLE eino_generation_jobs ADD COLUMN completion_push_sent_at TEXT;

-- Stable per-conversation ordering; timestamp precision alone is insufficient
-- when user and assistant messages are inserted within the same second.
ALTER TABLE eino_messages ADD COLUMN sequence INTEGER;
WITH ranked AS (
  SELECT id, ROW_NUMBER() OVER (PARTITION BY conversation_id ORDER BY created_at ASC, id ASC) AS n
  FROM eino_messages
)
UPDATE eino_messages SET sequence=(SELECT n FROM ranked WHERE ranked.id=eino_messages.id);
CREATE UNIQUE INDEX IF NOT EXISTS idx_eino_messages_conversation_sequence
  ON eino_messages(conversation_id, sequence);
CREATE UNIQUE INDEX IF NOT EXISTS idx_eino_jobs_one_active_per_conversation
  ON eino_generation_jobs(conversation_id)
  WHERE status IN ('pending','running');
