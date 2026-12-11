-- Student-facing profile customization: compact profile text, fixed bundled cover IDs,
-- one optimized avatar object per student, and visibility flags for optional fields.
ALTER TABLE students ADD COLUMN profile_bio TEXT;
ALTER TABLE students ADD COLUMN profile_location TEXT;
ALTER TABLE students ADD COLUMN profile_cover_id TEXT NOT NULL DEFAULT 'blueprint';
ALTER TABLE students ADD COLUMN profile_avatar_key TEXT;
ALTER TABLE students ADD COLUMN profile_bio_public INTEGER NOT NULL DEFAULT 1 CHECK(profile_bio_public IN (0, 1));
ALTER TABLE students ADD COLUMN profile_location_public INTEGER NOT NULL DEFAULT 0 CHECK(profile_location_public IN (0, 1));
ALTER TABLE students ADD COLUMN profile_department_public INTEGER NOT NULL DEFAULT 1 CHECK(profile_department_public IN (0, 1));
ALTER TABLE students ADD COLUMN profile_semester_public INTEGER NOT NULL DEFAULT 1 CHECK(profile_semester_public IN (0, 1));
CREATE INDEX IF NOT EXISTS idx_students_profile_avatar ON students(profile_avatar_key) WHERE profile_avatar_key IS NOT NULL;
