import assert from 'node:assert/strict';
import { extractEinoActionProposals } from '../services/api/src/eino.js';

const unreadIds = ['notice-owned-1', 'notice-owned-2'];

{
  const parsed = extractEinoActionProposals(
    'سأفتح لك الجدول الدراسي الآن.\n<EINO_ACTIONS>{"actions":[{"type":"navigate","target":"schedule"}]}</EINO_ACTIONS>',
  );
  assert.equal(parsed.message, 'سأفتح لك الجدول الدراسي الآن.');
  assert.deepEqual(parsed.actions, [{ type: 'navigate', target: 'schedule', label: 'الجدول الدراسي' }]);
}

{
  const parsed = extractEinoActionProposals(
    'وجدت إشعارين غير مقروءين.\n<EINO_ACTIONS>{"actions":[{"type":"mark_notifications_read","ids":["notice-owned-1","notice-not-owned","notice-owned-2","notice-owned-1"]}]}</EINO_ACTIONS>',
    { availableUnreadNotificationIds: unreadIds },
  );
  assert.equal(parsed.actions.length, 1);
  assert.deepEqual(parsed.actions[0].ids, unreadIds);
  assert.equal(parsed.actions[0].label, 'وضع 2 من الإشعارات كمقروءة');
}

{
  const parsed = extractEinoActionProposals(
    '<EINO_ACTIONS>{"actions":[{"type":"navigate","target":"javascript:alert(1)"},{"type":"delete_account"}]}</EINO_ACTIONS>',
  );
  assert.deepEqual(parsed.actions, []);
  assert.equal(parsed.message, '');
}

{
  const parsed = extractEinoActionProposals(
    'رد عادي دون أي إجراء.',
    { availableUnreadNotificationIds: unreadIds },
  );
  assert.equal(parsed.message, 'رد عادي دون أي إجراء.');
  assert.deepEqual(parsed.actions, []);
}

{
  const parsed = extractEinoActionProposals(
    'سأعلّم الإشعارات. <EINO_ACTIONS>{not-json}</EINO_ACTIONS>',
    { availableUnreadNotificationIds: unreadIds },
  );
  assert.equal(parsed.message, 'سأعلّم الإشعارات.');
  assert.deepEqual(parsed.actions, []);
}

console.log('Eino app-guide action contract: 5/5 passed');

{
  const statements = [];
  const db = {
    prepare(sql) {
      return {
        bind(...bindings) {
          return {
            async all() {
              statements.push({ sql, bindings, method: 'all' });
              if (sql.includes('FROM schedules')) return { results: [{ dayOfWeek: 0, startTime: '09:00', endTime: '10:00', room: 'A1', subjectName: 'رياضيات' }] };
              if (sql.includes('FROM notification_targets')) return { results: [{ id: 'mine-1', title: 'تحديث أكاديمي', type: 'academic' }] };
              throw new Error(`Unexpected queryAll SQL: ${sql}`);
            },
            async first() {
              statements.push({ sql, bindings, method: 'first' });
              if (sql.includes('FROM xp_events')) return { xpTotal: 250 };
              if (sql.includes('FROM material_progress')) return { started: 4, completed: 2 };
              throw new Error(`Unexpected queryOne SQL: ${sql}`);
            },
          };
        },
      };
    },
  };
  const { retrieveEinoLiveAppContext } = await import('../services/api/src/eino.js');
  const data = await retrieveEinoLiveAppContext(
    { env: { DB: db } },
    'student-1',
    { departmentId: 'dept-1', currentSemesterId: 'semester-2' },
    'اعرض جدولي وإشعاراتي وتقدمي ونقاط XP',
  );
  assert.equal(data.schedule.length, 1);
  assert.equal(data.notifications[0].id, 'mine-1');
  assert.equal(data.progress.xpTotal, 250);
  assert.equal(data.progress.level, 3);
  assert.ok(statements.some((entry) => entry.sql.includes('sch.department_id=? AND sch.semester_id=?') && entry.bindings.join('|') === 'dept-1|semester-2'));
  assert.ok(statements.some((entry) => entry.sql.includes('nt.student_id=?') && entry.bindings[0] === 'student-1'));
}

{
  let queryCount = 0;
  const db = { prepare() { queryCount += 1; throw new Error('A generic request should not load personalized app data.'); } };
  const { retrieveEinoLiveAppContext } = await import('../services/api/src/eino.js');
  const data = await retrieveEinoLiveAppContext(
    { env: { DB: db } },
    'student-1',
    { departmentId: 'dept-1', currentSemesterId: 'semester-2' },
    'اشرح لي قانون أوم',
  );
  assert.equal(queryCount, 0);
  assert.deepEqual(data.schedule, []);
  assert.equal(data.progress, null);
}

console.log('Eino live app-context checks: 2/2 passed');
