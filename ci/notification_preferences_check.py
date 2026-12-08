#!/usr/bin/env python3
"""SQLite and contract tests for student notification preferences."""
from pathlib import Path
import sqlite3

ROOT = Path(__file__).resolve().parents[1]
MIGRATIONS = ROOT / 'services/api/migrations'
conn = sqlite3.connect(':memory:')
conn.row_factory = sqlite3.Row
conn.executescript('\n'.join(p.read_text(encoding='utf-8') for p in sorted(MIGRATIONS.glob('*.sql'))))
conn.execute('PRAGMA foreign_keys=ON')

# Minimal valid student and notification fixtures.
conn.execute("INSERT INTO departments (id, name_ar, code) VALUES ('dep-1', 'قسم تجريبي', 'D1')")
conn.execute("INSERT INTO students (id, student_number, full_name, department_id) VALUES ('stu-1', '1001', 'طالب تجريبي', 'dep-1')")
for idx, category in enumerate(('general', 'news', 'events', 'achievement', 'academic', 'activity')):
    conn.execute(
        "INSERT INTO announcements (id, title, body, type, status) VALUES (?, ?, 'body', ?, 'published')",
        (f'ann-{idx}', category, category),
    )
    conn.execute(
        'INSERT INTO notification_targets (id, announcement_id, student_id) VALUES (?, ?, ?)',
        (f'target-{idx}', f'ann-{idx}', 'stu-1'),
    )

# No preferences row means the historical behavior remains enabled.
def category_query():
    return conn.execute("""
      SELECT a.type,
        CASE
          WHEN lower(trim(COALESCE(a.type, ''))) IN ('news') THEN COALESCE(np.news, 1)
          WHEN lower(trim(COALESCE(a.type, ''))) IN ('event', 'events', 'activity', 'activities') THEN COALESCE(np.events, 1)
          WHEN lower(trim(COALESCE(a.type, ''))) IN ('achievement', 'achievements') THEN COALESCE(np.achievements, 1)
          WHEN lower(trim(COALESCE(a.type, ''))) IN ('academic', 'academic_update', 'material', 'materials', 'schedule') THEN COALESCE(np.academic, 1)
          ELSE COALESCE(np.announcements, 1)
        END AS enabled
      FROM notification_targets nt
      JOIN announcements a ON a.id=nt.announcement_id
      LEFT JOIN student_notification_preferences np ON np.student_id=nt.student_id
      WHERE nt.student_id='stu-1'
      ORDER BY a.type
    """).fetchall()

assert all(row['enabled'] == 1 for row in category_query()), 'Existing students should keep all notification categories enabled.'

# Persist selective opt-outs and check all category aliases.
conn.execute("""
  INSERT INTO student_notification_preferences
    (student_id, announcements, news, events, achievements, academic, lecture_reminders)
  VALUES ('stu-1', 1, 0, 0, 0, 0, 1)
""")
values = {row['type']: row['enabled'] for row in category_query()}
assert values['general'] == 1
assert values['news'] == 0
assert values['events'] == 0
assert values['activity'] == 0
assert values['achievement'] == 0
assert values['academic'] == 0

# Partial API updates must not overwrite unrelated categories from another client.
conn.execute("""
  INSERT INTO student_notification_preferences (student_id, news)
  VALUES ('stu-1', 0)
  ON CONFLICT(student_id) DO UPDATE SET news=excluded.news
""")
conn.execute("""
  INSERT INTO student_notification_preferences (student_id, events)
  VALUES ('stu-1', 0)
  ON CONFLICT(student_id) DO UPDATE SET events=excluded.events
""")
prefs = conn.execute("SELECT news, events, announcements FROM student_notification_preferences WHERE student_id='stu-1'").fetchone()
assert prefs['news'] == 0 and prefs['events'] == 0 and prefs['announcements'] == 1

# The same predicate must be used by both in-app listing and push dispatch.
student_source = (ROOT / 'services/api/src/student.js').read_text(encoding='utf-8')
dispatch_source = (ROOT / 'services/api/src/notification_dispatch.js').read_text(encoding='utf-8')
index_source = (ROOT / 'services/api/src/index.js').read_text(encoding='utf-8')
assert 'student_notification_preferences' in student_source
assert 'student_notification_preferences' in dispatch_source
assert 'STUDENT_OPTED_OUT' in dispatch_source
assert 'AND ${preferenceEnabled}=1' in dispatch_source
assert 'const suppliedColumns = supplied.map((key) => columns[key])' in student_source
assert '...supplied.map((key) => notificationPreferenceValue(body[key]) ? 1 : 0)' in student_source
assert "path === '/student/notification-preferences' && request.method === 'GET'" in index_source
assert "path === '/student/notification-preferences' && request.method === 'PATCH'" in index_source

# A preference row is private to its student and cascades with student deletion.
conn.execute("INSERT INTO departments (id, name_ar, code) VALUES ('dep-2', 'قسم آخر', 'D2')")
conn.execute("INSERT INTO students (id, student_number, full_name, department_id) VALUES ('stu-2', '1002', 'طالب آخر', 'dep-2')")
conn.execute("INSERT INTO student_notification_preferences (student_id, news) VALUES ('stu-2', 0)")
assert conn.execute("SELECT news FROM student_notification_preferences WHERE student_id='stu-1'").fetchone()['news'] == 0
assert conn.execute("SELECT news FROM student_notification_preferences WHERE student_id='stu-2'").fetchone()['news'] == 0
conn.execute("DELETE FROM students WHERE id='stu-2'")
assert conn.execute("SELECT COUNT(*) FROM student_notification_preferences WHERE student_id='stu-2'").fetchone()[0] == 0

print('notification preferences check: defaults, category filtering, push opt-out contract and account isolation OK')
