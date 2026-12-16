#!/usr/bin/env python3
"""Validate the complete D1 migration chain and backend hardening invariants."""
from pathlib import Path
import re
import sqlite3
import sys

ROOT = Path(__file__).resolve().parents[1]
BACKEND = ROOT / "services/api"
MIGRATIONS = sorted(BACKEND.glob("migrations/*.sql"))
INDEX_JS = '\n'.join(p.read_text(encoding='utf-8') for p in (BACKEND / 'src').rglob('*.js'))

if not MIGRATIONS:
    raise SystemExit("No backend migrations found")

conn = sqlite3.connect(":memory:")
conn.execute("PRAGMA foreign_keys=ON")
for migration in MIGRATIONS:
    conn.executescript(migration.read_text(encoding="utf-8"))

fk_errors = list(conn.execute("PRAGMA foreign_key_check"))
if fk_errors:
    raise SystemExit(f"Foreign-key check failed: {fk_errors[:5]}")

required_tables = {
    "students", "departments", "semesters", "subjects", "materials", "schedules",
    "sessions", "staff_users", "notification_targets", "notification_devices",
    "notification_dispatch_queue", "comments", "comment_replies", "reactions",
    "comment_reactions", "market_items", "material_progress", "material_progress_events",
    "xp_events", "student_stats", "badges", "student_badges", "eino_memories",
    "student_chat_report_notifications",
}
tables = {r[0] for r in conn.execute("SELECT name FROM sqlite_master WHERE type='table'")}
missing = sorted(required_tables - tables)
if missing:
    raise SystemExit(f"Missing required tables: {missing}")
chat_columns = {row[1] for row in conn.execute("PRAGMA table_info(public_chat_messages)")}
if "sequence" not in chat_columns:
    raise SystemExit("Stable public-chat sequence column is missing")

student_columns = {row[1] for row in conn.execute("PRAGMA table_info(students)")}
required_profile_columns = {
    "profile_bio", "profile_location", "profile_cover_id", "profile_avatar_key",
    "profile_bio_public", "profile_location_public", "profile_department_public", "profile_semester_public",
}
missing_profile_columns = sorted(required_profile_columns - student_columns)
if missing_profile_columns:
    raise SystemExit(f"Missing student profile columns: {missing_profile_columns}")

required_indexes = {
    "idx_material_progress_material_student",
    "idx_comment_replies_student",
    "idx_comment_reactions_student",
    "idx_notification_queue_target",
    "idx_notification_targets_announcement_student",
    "idx_students_department_semester_active",
    "idx_subjects_department_semester_active",
    "idx_schedules_department_semester_active_time",
    "idx_notification_targets_student_read",
    "idx_student_chat_report_notifications_moderator",
    "idx_public_chat_sequence",
    "idx_public_chat_visible_sequence",
}
indexes = {r[0] for r in conn.execute("SELECT name FROM sqlite_master WHERE type='index'")}
missing_indexes = sorted(required_indexes - indexes)
if missing_indexes:
    raise SystemExit(f"Missing hardening indexes: {missing_indexes}")

# Rapid chat posts must receive monotonically increasing server sequence values,
# independently of timestamp precision or random UUID ordering.
conn.execute("INSERT INTO departments (id, name_ar, code) VALUES ('chat-test-dept', 'قسم اختبار', 'CHAT-TEST')")
conn.execute("INSERT INTO students (id, student_number, full_name, department_id) VALUES ('chat-test-student', 'CHAT-TEST-001', 'طالب اختبار', 'chat-test-dept')")
for message_id in ('z-message-id-000000000000', 'a-message-id-000000000000', 'm-message-id-000000000000'):
    conn.execute("INSERT INTO public_chat_messages (id, student_id, body, created_at, sequence) VALUES (?, 'chat-test-student', 'test', '2026-12-16 12:00:00', (SELECT COALESCE(MAX(sequence), 0) + 1 FROM public_chat_messages))", (message_id,))
sequence_rows = list(conn.execute("SELECT id, sequence FROM public_chat_messages ORDER BY sequence"))
if [row[0] for row in sequence_rows] != ['z-message-id-000000000000', 'a-message-id-000000000000', 'm-message-id-000000000000']:
    raise SystemExit("Public chat sequence does not preserve database insertion order")
first_sequence = sequence_rows[0][1]
after_rows = list(conn.execute("SELECT id FROM public_chat_messages WHERE sequence > ? ORDER BY sequence", (first_sequence,)))
if len(after_rows) != 2 or after_rows[0][0] != 'a-message-id-000000000000':
    raise SystemExit("Public chat incremental after cursor is not sequence ordered")

# Verify the intentional material policy: students may explicitly browse
# historical semesters, including archived/inactive terms, while remaining
# constrained to their own department.
if "async function effectiveMaterialSemester" not in INDEX_JS:
    raise SystemExit("Historical material semester resolver is missing")
materials_start = INDEX_JS.index("async function materials")
materials_end = INDEX_JS.index("async function materialById", materials_start)
materials_code = INDEX_JS[materials_start:materials_end]
if "effectiveMaterialSemester(ctx, a.session, requestedSemester)" not in materials_code or "s.department_id = ?" not in materials_code:
    raise SystemExit("Material endpoint no longer preserves historical-semester access policy")

# Verify the intentional Drive coupling: D1 deletion must stop when external
# Drive deletion fails.
if "DRIVE_DELETE_FAILED" not in INDEX_JS or "لم يتم حذف سجل D1" not in INDEX_JS:
    raise SystemExit("Drive deletion coupling guard is missing")

# Regression checks for the specific backend fixes.
checks = {
    "event comment type": "const table = type === 'event' ? 'events' : type === 'announcement' ? 'announcements' : type === 'achievement' ? 'achievements' : 'news';",
    "student reply cleanup": "DELETE FROM comment_replies WHERE student_id=?",
    "student Eino memory cleanup": "DELETE FROM eino_memories WHERE student_id=?",
    "atomic XP condition": "INSERT INTO xp_events (id, student_id, event_type, source_id, xp)\n    SELECT ?, ?, ?, ?, ?",
    "set based notifications": "INSERT INTO notification_targets (id, announcement_id, student_id)\n    SELECT lower(hex(randomblob(16))), ?, s.id",
    "batched badges": "ctx.env.DB.batch(\n    eligible.map",
    "external timeout helper": "async function fetchWithTimeout",
    "atomic student auth lock": "failed_login_attempts = failed_login_attempts + 1",
    "atomic staff auth lock": "UPDATE staff_users\n      SET failed_login_attempts = failed_login_attempts + 1",
    "set based notification read": "UPDATE notification_targets SET read_at = COALESCE(read_at, ?)",
    "student chat report moderator notifications": "INSERT OR IGNORE INTO student_chat_report_notifications",
    "student chat report notification read": "UPDATE student_chat_report_notifications SET read_at = COALESCE(read_at, CURRENT_TIMESTAMP)",
    "PDF-only academic list": "lower(trim(COALESCE(m.mime_type, ''))) = 'application/pdf'",
}
for name, needle in checks.items():
    if needle not in INDEX_JS:
        raise SystemExit(f"Regression check failed: {name}")

print(f"Backend schema validation passed: {len(MIGRATIONS)} migrations, {len(tables)} tables, {len(indexes)} indexes")
