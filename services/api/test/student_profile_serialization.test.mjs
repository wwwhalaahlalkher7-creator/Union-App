import test from 'node:test';
import assert from 'node:assert/strict';
import { serializeStudentProfile } from '../src/student.js';

const context = () => ({
  request: new Request('https://trinex-api.example/api/v1/public/students/student-1'),
});

const baseRow = {
  id: 'student-1',
  studentNumber: 'ENG-2026-001',
  fullName: 'Student Name',
  departmentName: 'Electrical Engineering',
  semesterName: 'Semester 5',
  profile_bio: 'Short introduction',
  profile_location: 'Shendi',
  profile_cover_id: 'emerald',
  profile_avatar_key: 'media/profile-avatars/student-1/avatar.webp',
  profile_bio_public: 1,
  profile_location_public: 1,
  profile_department_public: 1,
  profile_semester_public: 1,
};

test('profile owner receives own university number and all own fields', () => {
  const result = serializeStudentProfile(context(), baseRow, 'student-1');
  assert.equal(result.isOwnProfile, true);
  assert.equal(result.studentNumber, 'ENG-2026-001');
  assert.equal(result.departmentName, 'Electrical Engineering');
  assert.equal(result.semesterName, 'Semester 5');
  assert.equal(result.bio, 'Short introduction');
  assert.equal(result.location, 'Shendi');
  assert.deepEqual(result.privacy, {
    bio: true,
    location: true,
    department: true,
    semester: true,
  });
});

test('other students never receive university number or private fields', () => {
  const row = {
    ...baseRow,
    profile_bio_public: 0,
    profile_location_public: 0,
    profile_department_public: 0,
    profile_semester_public: 0,
  };
  const result = serializeStudentProfile(context(), row, 'student-2');
  assert.equal(result.isOwnProfile, false);
  assert.equal(result.fullName, 'Student Name');
  assert.equal(result.bio, null);
  assert.equal(result.location, null);
  assert.equal(result.departmentName, null);
  assert.equal(result.semesterName, null);
  assert.equal('studentNumber' in result, false);
  assert.equal('privacy' in result, false);
  assert.match(result.avatarUrl, /^https:\/\/trinex-api\.example\/api\/v1\/media\//);
});

test('public profile returns only fields whose visibility flags are enabled', () => {
  const result = serializeStudentProfile(context(), {
    ...baseRow,
    profile_bio_public: 1,
    profile_location_public: 0,
    profile_department_public: 1,
    profile_semester_public: 0,
  }, 'student-3');
  assert.equal(result.bio, 'Short introduction');
  assert.equal(result.location, null);
  assert.equal(result.departmentName, 'Electrical Engineering');
  assert.equal(result.semesterName, null);
  assert.equal('studentNumber' in result, false);
});

test('unknown bundled cover IDs safely fall back to the default cover', () => {
  const result = serializeStudentProfile(context(), {
    ...baseRow,
    profile_cover_id: 'https://untrusted.example/cover.webp',
  }, 'student-2');
  assert.equal(result.coverId, 'blueprint');
});
