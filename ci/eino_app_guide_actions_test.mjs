import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { EINO_APP_FEATURES, EINO_APP_SCREENS, getEinoAppGuideContext } from '../services/api/src/eino_app_guide.js';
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
    'هذه خطوات التنزيل.\n<EINO_ACTIONS>{"actions":[{"type":"show_feature_guide","featureId":"downloads"},{"type":"show_feature_guide","featureId":"fake_screen"}]}</EINO_ACTIONS>',
    { userMessage: 'أريد أن تشرح لي التنزيلات' },
  );
  assert.equal(parsed.actions.length, 1);
  assert.deepEqual(parsed.actions[0], { type: 'navigate', target: 'downloads', guide: true, label: 'فتح التنزيلات وشرحها' });
}

{
  const parsed = extractEinoActionProposals(
    '<EINO_ACTIONS>{"actions":[{"type":"navigate","target":"/made-up-route"},{"type":"show_feature_guide","featureId":"unknown"}]}</EINO_ACTIONS>',
  );
  assert.deepEqual(parsed.actions, []);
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

console.log('Eino app-guide action contract: 7/7 passed');

{
  const parsed = extractEinoActionProposals(
    'تمام، سأوصلك إلى المكان الصحيح وأرشدك خطوة بخطوة.',
    { userMessage: 'أبغى أغير كلمة السر' },
  );
  assert.equal(parsed.actions.length, 1);
  assert.deepEqual(parsed.actions[0], {
    type: 'navigate',
    target: 'account-settings',
    guide: true,
    label: 'فتح إعدادات الحساب وبدء شرح تغيير كلمة المرور',
  });
}

{
  const parsed = extractEinoActionProposals(
    'كلمة المرور مهمة لحماية حسابك.',
    { userMessage: 'هل كلمة المرور الحالية آمنة؟' },
  );
  assert.deepEqual(parsed.actions, []);
}

{
  const parsed = extractEinoActionProposals(
    'يمكنك مراجعة هذا الشرح. <EINO_ACTIONS>{"actions":[{"type":"show_feature_guide","featureId":"password"}]}</EINO_ACTIONS>',
    { userMessage: 'كيف أغيّر كلمة المرور؟' },
  );
  assert.equal(parsed.actions.length, 1);
  assert.equal(parsed.actions[0].type, 'navigate');
  assert.equal(parsed.actions[0].guide, true);
}

console.log('Eino conversational guided navigation: 3/3 passed');


{
  const cases = [
    ['بدي أشوف الجدول الدراسي', 'schedule'],
    ['كيف أستخدم الأدوات الهندسية؟', 'tools'],
    ['عايز أفتح السوق الطلابي', 'market'],
    ['أريد عرض المواد الدراسية', 'materials'],
    ['افتح لي صفحة الإشعارات', 'notifications'],
    ['أبغى أفتح إعدادات التطبيق', 'settings'],
    ['أريد فتح المحادثة العامة', 'general-chat'],
    ['افتح لي صفحة الملاحظات والبلاغات', 'feedback'],
  ];
  for (const [userMessage, target] of cases) {
    const parsed = extractEinoActionProposals('سأوصلك وأشرح لك القسم.', { userMessage });
    assert.equal(parsed.actions[0]?.type, 'navigate', userMessage);
    assert.equal(parsed.actions[0]?.target, target, userMessage);
    assert.equal(parsed.actions[0]?.guide, true, userMessage);
  }
  const mentionOnly = extractEinoActionProposals('سأشرح لك.', { userMessage: 'ما رأيك في الجدول الدراسي؟' });
  assert.deepEqual(mentionOnly.actions, []);
  const modelOverreach = extractEinoActionProposals('<EINO_ACTIONS>{\"actions\":[{\"type\":\"show_feature_guide\",\"featureId\":\"tools\"}]}</EINO_ACTIONS>', { userMessage: 'ما هي الأدوات الهندسية؟' });
  assert.deepEqual(modelOverreach.actions, [], 'a model-proposed tour must not auto-navigate on a mention-only question');
}

console.log('Eino multi-feature guided intent checks: 9/9 passed');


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

{
  const screen = await readFile(new URL('../apps/student/lib/features/eino/eino_screen.dart', import.meta.url), 'utf8');
  const repository = await readFile(new URL('../apps/student/lib/data/repositories/eino_repository.dart', import.meta.url), 'utf8');
  const routeBlock = screen.match(/const routes = <String, String>\{([\s\S]*?)\n    \};/);
  assert.ok(routeBlock, 'Flutter navigation allow-list must exist');
  const flutterRoutes = [...routeBlock[1].matchAll(/'([^']+)'\s*:/g)].map((match) => match[1]).sort();
  assert.deepEqual(flutterRoutes, Object.entries(EINO_APP_SCREENS).filter(([, value]) => typeof value.route === 'string').map(([id]) => id).sort(), 'Backend guide and Flutter route allow-lists must match exactly');
  for (const featureId of Object.keys(EINO_APP_FEATURES)) assert.ok(repository.includes(`'${featureId}'`), `Flutter must validate guide feature ${featureId}`);
  const unknown = getEinoAppGuideContext('made-up-screen');
  assert.equal(unknown.currentScreen, null, 'Unknown current screen must not be accepted');
  assert.equal(unknown.version, 3);
  for (const featureId of ['home', 'media', 'student', 'tools', 'market', 'xp', 'materials', 'settings', 'more']) assert.ok(EINO_APP_FEATURES[featureId]?.steps?.length >= 2, `Guide ${featureId} must contain documented steps`);
}

console.log('Eino app-guide registry consistency: passed');


{
  const shell = await readFile(new URL('../apps/student/lib/shared/widgets/trinex_shell.dart', import.meta.url), 'utf8');
  const tourHost = await readFile(new URL('../apps/student/lib/shared/widgets/eino_feature_tour_host.dart', import.meta.url), 'utf8');
  assert.match(shell, /EinoFeatureTourHost\(featureId: widget\.featureTourId/);
  assert.match(tourHost, /ShowcaseView\.register\(/);
  assert.match(tourHost, /ShowcaseView\.getNamed\(einoFeatureTourShowcaseScope\)/);
  assert.match(tourHost, /view\.startShowCase\(/);
  assert.match(tourHost, /EinoTourVisibility\(/);
  assert.match(tourHost, /_tourCompleted/);
  const tourTargets = await readFile(new URL('../apps/student/lib/shared/widgets/eino_tour_targets.dart', import.meta.url), 'utf8');
  assert.match(tourTargets, /if \(!shouldAttach\) return child;/);
  assert.match(tourTargets, /return Showcase\(/);
  assert.match(tourHost, /Timer\.periodic/);
  assert.match(tourHost, /EinoFace\(\s*size: 48/);
  const accountScreen = await readFile(new URL('../apps/student/lib/features/settings/student_account_screen.dart', import.meta.url), 'utf8');
  const einoScreen = await readFile(new URL('../apps/student/lib/features/eino/eino_screen.dart', import.meta.url), 'utf8');
  assert.match(accountScreen, /globalFloatingActionWidget:/);
  assert.match(accountScreen, /EinoTourCoachBubble\(text: text\)/);
  assert.match(accountScreen, /Timer\.periodic\(const Duration\(milliseconds: 22\)/);
  assert.match(accountScreen, /EinoFace\(size: 48, talking:/);
  assert.match(einoScreen, /action\.type == 'navigate' && action\.guide/);
  assert.match(einoScreen, /action\.type == 'show_feature_guide'/);
  assert.match(einoScreen, /if \(isNavigation && action\.guide\) \{/);
}
console.log('Eino in-conversation guided tour UI contract: passed');

{
  const targets = await readFile(new URL('../apps/student/lib/shared/widgets/eino_tour_targets.dart', import.meta.url), 'utf8');
  const host = await readFile(new URL('../apps/student/lib/shared/widgets/eino_feature_tour_host.dart', import.meta.url), 'utf8');
  const schedule = await readFile(new URL('../apps/student/lib/features/schedule/schedule_screen.dart', import.meta.url), 'utf8');
  const materials = await readFile(new URL('../apps/student/lib/features/materials/materials_screen.dart', import.meta.url), 'utf8');
  const downloads = await readFile(new URL('../apps/student/lib/features/materials/downloads_screen.dart', import.meta.url), 'utf8');
  assert.match(targets, /case 'schedule':[\s\S]*einoScheduleViewKey[\s\S]*einoSchedulePeriodKey[\s\S]*einoScheduleDaysKey[\s\S]*einoScheduleLecturesKey/);
  assert.match(targets, /case 'materials':[\s\S]*einoMaterialsSemesterKey[\s\S]*einoMaterialsSearchKey[\s\S]*einoMaterialsListKey/);
  assert.match(targets, /case 'downloads':[\s\S]*einoDownloadsActiveKey[\s\S]*einoDownloadsListKey/);
  assert.match(host, /configuredSteps[\s\S]*?view\.isTargetRendered\(step\.key\)/);
  assert.match(host, /visibleSteps\.map\(\(step\) => step\.key\)/);
  for (const key of ['einoScheduleViewKey', 'einoSchedulePeriodKey', 'einoScheduleDaysKey', 'einoScheduleLecturesKey']) {
    assert.ok(schedule.includes(`targetKey: ${key}`), `Schedule must attach real Showcase target ${key}`);
  }
  for (const key of ['einoMaterialsSemesterKey', 'einoMaterialsSearchKey']) {
    assert.ok(materials.includes(`targetKey: ${key}`), `Materials must attach real Showcase target ${key}`);
  }
  assert.match(materials, /targetKey: _tourKeyForMaterialGroup\(groupIndex\)/);
  assert.match(materials, /index == 0[\s\S]*?einoMaterialsListKey/);
  assert.ok(downloads.includes('targetKey: einoDownloadsActiveKey'));
  assert.match(downloads, /targetKey: _tourKeyForSavedItem\(item\.materialId\)/);
}
console.log('Eino element-level multi-step tour anchors: passed');

{
  const targets = await readFile(new URL('../apps/student/lib/shared/widgets/eino_tour_targets.dart', import.meta.url), 'utf8');
  const screens = {
    tools: await readFile(new URL('../apps/student/lib/features/tools/tools_screen.dart', import.meta.url), 'utf8'),
    converter: await readFile(new URL('../apps/student/lib/features/tools/unit_converter_tab.dart', import.meta.url), 'utf8'),
    student: await readFile(new URL('../apps/student/lib/features/student/student_screen.dart', import.meta.url), 'utf8'),
    home: await readFile(new URL('../apps/student/lib/features/home/home_screen.dart', import.meta.url), 'utf8'),
    market: await readFile(new URL('../apps/student/lib/features/market/market_screen.dart', import.meta.url), 'utf8'),
    media: await readFile(new URL('../apps/student/lib/features/news/media_screen.dart', import.meta.url), 'utf8'),
  };
  for (const [feature, keys] of Object.entries({
    tools: ['einoToolsTabsKey', 'einoToolsInputKey'],
    student: ['einoStudentHeaderKey', 'einoStudentStatsKey'],
    home: ['einoHomeScheduleKey', 'einoHomeShortcutsKey', 'einoHomeNewsKey'],
    market: ['einoMarketSearchKey', 'einoMarketFiltersKey', 'einoMarketItemsKey'],
    media: ['einoMediaTabsKey', 'einoMediaItemsKey'],
  })) {
    assert.match(targets, new RegExp(`case '${feature}':[\\s\\S]*${keys[0]}[\\s\\S]*${keys.at(-1)}`));
    for (const key of keys) {
      const source = feature === 'tools' && key === 'einoToolsInputKey' ? screens.converter : screens[feature];
      assert.ok(source.includes(`targetKey: ${key}`), `${feature} must attach real Showcase target ${key}`);
    }
  }
}
console.log('Eino additional element-level tours (tools/profile/home/market/media): passed');

{
  const targets = await readFile(new URL('../apps/student/lib/shared/widgets/eino_tour_targets.dart', import.meta.url), 'utf8');
  const screens = {
    notifications: await readFile(new URL('../apps/student/lib/features/notifications/notifications_screen.dart', import.meta.url), 'utf8'),
    settings: await readFile(new URL('../apps/student/lib/features/settings/settings_screen.dart', import.meta.url), 'utf8'),
    xp: await readFile(new URL('../apps/student/lib/features/xp/xp_screen.dart', import.meta.url), 'utf8'),
    more: await readFile(new URL('../apps/student/lib/features/more/more_screen.dart', import.meta.url), 'utf8'),
    chat: await readFile(new URL('../apps/student/lib/features/chat/general_chat_screen.dart', import.meta.url), 'utf8'),
    feedback: await readFile(new URL('../apps/student/lib/features/feedback/feedback_screen.dart', import.meta.url), 'utf8'),
  };
  const expected = {
    notifications: ['einoNotificationsSummaryKey', 'einoNotificationsListKey'],
    settings: ['einoSettingsLanguageKey', 'einoSettingsThemeKey', 'einoSettingsNotificationsKey'],
    xp: ['einoXpProgressKey', 'einoXpBadgesKey'],
    more: ['einoMoreServicesKey'],
    'general-chat': ['einoChatTimelineKey', 'einoChatComposerKey'],
    feedback: ['einoFeedbackCategoryKey', 'einoFeedbackDetailsKey', 'einoFeedbackSubmitKey'],
  };
  const sourceFor = { notifications: screens.notifications, settings: screens.settings, xp: screens.xp, more: screens.more, 'general-chat': screens.chat, feedback: screens.feedback };
  for (const [feature, keys] of Object.entries(expected)) {
    const caseStart = targets.indexOf(`case '${feature}':`);
    assert.ok(caseStart >= 0, `${feature} tour must be registered`);
    const caseEnd = targets.indexOf('    case ', caseStart + 1);
    const caseBody = targets.slice(caseStart, caseEnd < 0 ? targets.length : caseEnd);
    let previous = -1;
    for (const key of keys) {
      const position = caseBody.indexOf(key);
      assert.ok(position > previous, `${feature} tour step ${key} must be registered in order`);
      previous = position;
    }
    for (const key of keys) assert.ok(sourceFor[feature].includes(`targetKey: ${key}`), `${feature} must attach real Showcase target ${key}`);
  }
  assert.match(screens.feedback, /إينو لا ترسله نيابةً عنك/);
}
console.log('Eino remaining element-level tours (notifications/settings/xp/more/chat/feedback): passed');
