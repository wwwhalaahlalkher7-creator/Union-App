import test from 'node:test';
import assert from 'node:assert/strict';
import { serializeChatMessage } from '../src/chat.js';
import { mediaGet } from '../src/media.js';

const makeContext = (url = 'https://api.trinex.example/api/v1/chat/messages') => ({
  request: new Request(url),
  requestId: 'test-request',
  cors: {},
});

test('chat message serializer exposes the sender avatar URL, not the storage key', () => {
  const result = serializeChatMessage(makeContext(), {
    id: 'message-1',
    studentId: 'student-1',
    fullName: 'Student One',
    profileAvatarKey: 'media/profile-avatars/student-1/avatar.webp',
  });

  assert.equal(
    result.avatarUrl,
    'https://api.trinex.example/api/v1/media/media/profile-avatars/student-1/avatar.webp',
  );
  assert.equal('profileAvatarKey' in result, false);
  assert.equal(result.studentId, 'student-1');
});

test('chat message serializer returns a null avatar when the student has no photo', () => {
  const result = serializeChatMessage(makeContext(), { id: 'message-2', profileAvatarKey: null });
  assert.equal(result.avatarUrl, null);
});

test('public immutable media response exposes cache headers for Workers Cache', async () => {
  let r2Reads = 0;
  const ctx = {
    ...makeContext('https://api.trinex.example/api/v1/media/media/profile-avatars/student-1/avatar.webp'),
    path: '/media/media/profile-avatars/student-1/avatar.webp',
    env: {
      MEDIA_BUCKET: {
        async get(key) {
          r2Reads += 1;
          assert.equal(key, 'media/profile-avatars/student-1/avatar.webp');
          return {
            body: new Response('webp-image-bytes').body,
            httpEtag: '\"avatar-v1\"',
            writeHttpMetadata(headers) {
              headers.set('content-type', 'image/webp');
              headers.set('cache-control', 'public, max-age=86400, s-maxage=604800, immutable');
            },
          };
        },
      },
    },
  };

  const response = await mediaGet(ctx);
  assert.equal(response.status, 200);
  assert.equal(await response.text(), 'webp-image-bytes');
  assert.match(response.headers.get('cache-control') || '', /public/);
  assert.match(response.headers.get('cache-control') || '', /s-maxage=604800/);
  assert.equal(r2Reads, 1);
});
