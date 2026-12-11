-- In-app notifications for student moderators when a public-chat message is reported.
CREATE TABLE IF NOT EXISTS student_chat_report_notifications (
  id TEXT PRIMARY KEY,
  report_id TEXT NOT NULL REFERENCES chat_reports(id) ON DELETE CASCADE,
  moderator_student_id TEXT NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  reported_message_id TEXT NOT NULL REFERENCES public_chat_messages(id) ON DELETE CASCADE,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  read_at TEXT,
  UNIQUE(report_id, moderator_student_id)
);

CREATE INDEX IF NOT EXISTS idx_student_chat_report_notifications_moderator
  ON student_chat_report_notifications(moderator_student_id, created_at DESC);
