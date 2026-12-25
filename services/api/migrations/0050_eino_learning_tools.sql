PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS eino_learning_events (
  id TEXT PRIMARY KEY,
  student_id TEXT NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  topic TEXT NOT NULL CHECK(length(topic) BETWEEN 1 AND 160),
  event_type TEXT NOT NULL CHECK(event_type IN ('study','practice','quiz','mastery')),
  minutes INTEGER NOT NULL DEFAULT 0 CHECK(minutes BETWEEN 0 AND 600),
  score REAL CHECK(score IS NULL OR (score >= 0 AND score <= 100)),
  notes TEXT,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS idx_eino_learning_student_created ON eino_learning_events(student_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_eino_learning_student_topic ON eino_learning_events(student_id, topic, created_at DESC);

CREATE TABLE IF NOT EXISTS eino_quizzes (
  id TEXT PRIMARY KEY,
  student_id TEXT NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  title TEXT NOT NULL CHECK(length(title) BETWEEN 1 AND 160),
  subject TEXT,
  questions_json TEXT NOT NULL CHECK(length(questions_json) <= 60000),
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS idx_eino_quizzes_student_created ON eino_quizzes(student_id, created_at DESC);

CREATE TABLE IF NOT EXISTS eino_quiz_attempts (
  id TEXT PRIMARY KEY,
  quiz_id TEXT NOT NULL REFERENCES eino_quizzes(id) ON DELETE CASCADE,
  student_id TEXT NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  answers_json TEXT NOT NULL CHECK(length(answers_json) <= 30000),
  score REAL NOT NULL CHECK(score >= 0 AND score <= 100),
  correct_count INTEGER NOT NULL,
  total_count INTEGER NOT NULL,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS idx_eino_quiz_attempts_student ON eino_quiz_attempts(student_id, created_at DESC);
