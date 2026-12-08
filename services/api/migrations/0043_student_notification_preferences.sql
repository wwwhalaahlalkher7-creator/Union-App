-- Student-controlled notification categories. Existing students retain the
-- historical behavior (all broadcast categories enabled); lecture reminders
-- are scheduled on each device locally, while this opt-in preference is
-- stored on the student account so the setting follows the student.
CREATE TABLE IF NOT EXISTS student_notification_preferences (
  student_id TEXT PRIMARY KEY REFERENCES students(id) ON DELETE CASCADE,
  announcements INTEGER NOT NULL DEFAULT 1 CHECK (announcements IN (0, 1)),
  news INTEGER NOT NULL DEFAULT 1 CHECK (news IN (0, 1)),
  events INTEGER NOT NULL DEFAULT 1 CHECK (events IN (0, 1)),
  achievements INTEGER NOT NULL DEFAULT 1 CHECK (achievements IN (0, 1)),
  academic INTEGER NOT NULL DEFAULT 1 CHECK (academic IN (0, 1)),
  lecture_reminders INTEGER NOT NULL DEFAULT 0 CHECK (lecture_reminders IN (0, 1)),
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
