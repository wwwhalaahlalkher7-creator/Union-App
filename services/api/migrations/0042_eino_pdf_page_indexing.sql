-- Page-aware PDF indexing, bounded queue controls, and privacy-safe daily usage.
ALTER TABLE eino_material_chunks ADD COLUMN page_number INTEGER;

ALTER TABLE eino_material_index_queue ADD COLUMN priority INTEGER NOT NULL DEFAULT 0;
ALTER TABLE eino_material_index_queue ADD COLUMN pages_indexed INTEGER NOT NULL DEFAULT 0;
ALTER TABLE eino_material_index_queue ADD COLUMN pages_estimated INTEGER NOT NULL DEFAULT 0;
ALTER TABLE eino_material_index_queue ADD COLUMN characters_indexed INTEGER NOT NULL DEFAULT 0;
ALTER TABLE eino_material_index_queue ADD COLUMN last_started_at TEXT;

CREATE INDEX IF NOT EXISTS idx_eino_index_queue_priority
  ON eino_material_index_queue(status, priority DESC, queued_at ASC);

CREATE TABLE IF NOT EXISTS eino_pdf_index_daily_usage (
  usage_date TEXT PRIMARY KEY,
  pages_processed INTEGER NOT NULL DEFAULT 0,
  documents_processed INTEGER NOT NULL DEFAULT 0,
  characters_extracted INTEGER NOT NULL DEFAULT 0,
  updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
