from pathlib import Path
import sqlite3

root = Path(__file__).resolve().parents[1]
migration = (root / 'services/api/migrations/0041_eino_material_chunks_fts.sql').read_text(encoding='utf-8')
checks = {
    'FTS5 virtual table declared': 'USING fts5(' in migration,
    'insert trigger declared': 'eino_material_chunks_fts_ai' in migration,
    'update trigger declared': 'eino_material_chunks_fts_au' in migration,
    'delete trigger declared': 'eino_material_chunks_fts_ad' in migration,
    'existing chunk backfill declared': 'FROM eino_material_chunks c' in migration,
}
for label, passed in checks.items():
    print(('PASS' if passed else 'FAIL') + ' ' + label)
if not all(checks.values()):
    raise SystemExit('Eino FTS migration static check failed')

con = sqlite3.connect(':memory:')
con.execute('CREATE TABLE materials (id TEXT PRIMARY KEY, title TEXT, subject_id TEXT, active INTEGER)')
con.execute('CREATE TABLE subjects (id TEXT PRIMARY KEY, name_ar TEXT, department_id TEXT, active INTEGER)')
con.execute("INSERT INTO subjects VALUES('s1','الفيزياء','d1',1)")
con.execute("INSERT INTO materials VALUES('m1','قانون أوم','s1',1)")
con.execute("INSERT INTO materials VALUES('m2','الطاقة الكهربائية','s1',1)")
con.execute('''CREATE TABLE eino_material_chunks (
    id TEXT PRIMARY KEY, material_id TEXT NOT NULL, department_id TEXT NOT NULL,
    semester_id TEXT, chunk_index INTEGER NOT NULL, content TEXT NOT NULL,
    content_hash TEXT NOT NULL, indexed_at TEXT DEFAULT CURRENT_TIMESTAMP,
    UNIQUE(material_id, chunk_index))''')
con.execute("INSERT INTO eino_material_chunks(id,material_id,department_id,semester_id,chunk_index,content,content_hash) VALUES('before','m1','d1',NULL,0,'قانون أوم يربط الجهد والتيار والمقاومة','h1')")
con.executescript(migration)
assert con.execute("SELECT chunk_id FROM eino_material_chunks_fts WHERE eino_material_chunks_fts MATCH 'الجهد OR المقاومة'").fetchall() == [('before',)]
retrieval_sql = """SELECT c.material_id AS materialId, c.chunk_index AS chunkIndex, c.content,
    m.title, s.name_ar AS subjectName
  FROM eino_material_chunks_fts f
  JOIN eino_material_chunks c ON c.id = f.chunk_id
  JOIN materials m ON m.id = c.material_id AND m.active = 1
  JOIN subjects s ON s.id = m.subject_id AND s.active = 1
  WHERE eino_material_chunks_fts MATCH ?
    AND c.department_id = ? AND s.department_id = ?
  ORDER BY bm25(eino_material_chunks_fts), c.chunk_index ASC LIMIT 80"""
retrieved = con.execute(retrieval_sql, ('"قانو"* OR "الجهد"*', 'd1', 'd1')).fetchall()
assert retrieved and retrieved[0][0] == 'm1', 'FTS retrieval query should preserve material joins and department scope'
con.execute("INSERT INTO eino_material_chunks(id,material_id,department_id,semester_id,chunk_index,content,content_hash) VALUES('after','m2','d1',NULL,0,'الطاقة في الدائرة الكهربائية','h2')")
assert con.execute("SELECT count(*) FROM eino_material_chunks_fts WHERE eino_material_chunks_fts MATCH 'الطاقة'").fetchone()[0] == 1
con.execute("UPDATE eino_material_chunks SET content='المجال المغناطيسي' WHERE id='before'")
assert con.execute("SELECT count(*) FROM eino_material_chunks_fts WHERE eino_material_chunks_fts MATCH 'الجهد'").fetchone()[0] == 0
assert con.execute("SELECT count(*) FROM eino_material_chunks_fts WHERE eino_material_chunks_fts MATCH 'المغناطيسي'").fetchone()[0] == 1
con.execute("DELETE FROM eino_material_chunks WHERE id='after'")
assert con.execute("SELECT count(*) FROM eino_material_chunks_fts WHERE eino_material_chunks_fts MATCH 'الطاقة'").fetchone()[0] == 0
print('Eino FTS migration and trigger checks passed.')
