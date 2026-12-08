-- D1 FTS5 index for department-scoped Eino material retrieval.
-- The source of truth remains eino_material_chunks; triggers keep the search
-- index in sync without requiring the PDF indexing worker to manage two stores.
CREATE VIRTUAL TABLE IF NOT EXISTS eino_material_chunks_fts USING fts5(
  chunk_id UNINDEXED,
  content,
  tokenize = 'unicode61 remove_diacritics 2'
);

CREATE TRIGGER IF NOT EXISTS eino_material_chunks_fts_ai
AFTER INSERT ON eino_material_chunks
BEGIN
  INSERT INTO eino_material_chunks_fts(rowid, chunk_id, content)
  VALUES (new.rowid, new.id, new.content);
END;

CREATE TRIGGER IF NOT EXISTS eino_material_chunks_fts_ad
AFTER DELETE ON eino_material_chunks
BEGIN
  DELETE FROM eino_material_chunks_fts WHERE rowid = old.rowid;
END;

CREATE TRIGGER IF NOT EXISTS eino_material_chunks_fts_au
AFTER UPDATE OF id, content ON eino_material_chunks
BEGIN
  DELETE FROM eino_material_chunks_fts WHERE rowid = old.rowid;
  INSERT INTO eino_material_chunks_fts(rowid, chunk_id, content)
  VALUES (new.rowid, new.id, new.content);
END;

-- Backfill chunks already present before this migration is applied.
INSERT INTO eino_material_chunks_fts(rowid, chunk_id, content)
SELECT c.rowid, c.id, c.content
  FROM eino_material_chunks c
 WHERE NOT EXISTS (
   SELECT 1 FROM eino_material_chunks_fts f WHERE f.rowid = c.rowid
 );
