import { einoMathAdvanced } from './eino.js';
import { einoJobStatus } from './eino_jobs.js';
import { databaseErrorResponse, error, logEvent } from './core.js';
export { TrinexScheduler } from './scheduler.js';
import { publicVersion, appUpdate, health, publicContentDetail, publicStudentProfile, publicList, publicMaterials, publicSettings, publicMarketItems } from './public.js';
import { mediaGet, adminMediaUpload } from './media.js';
import { publicChatMessages, createPublicChatMessage, createPublicChatMessagesBatch, deleteOwnPublicChatMessage, reportPublicChatMessage } from './chat.js';
import { recordUsageEvent } from './analytics.js';
import {
  login, registerStudent, studentChangePassword, forgotStudentPassword, resetStudentPassword, staffLogin, staffBootstrap, staffMe, staffUpdateProfile, staffChangePassword,
  refresh, logout, authMe,
} from './auth.js';
import {
  studentMe, studentProfileUpdate, studentProfileAvatarUpload, updateStudentSemester, studentStats, studentNotifications, studentNotificationRead, studentNotificationDelete,
  studentNotificationPreferencesGet, studentNotificationPreferencesUpdate, registerNotificationDevice, unregisterNotificationDevice,
} from './student.js';
import {
  semesters, departments, subjects, materials, exams, materialFile, materialById, schedule,
  progress, xp, badges, materialProgress,
} from './academic.js';
import {
  comments, createComment, replies, createReply, reaction, commentReaction, removeReaction, removeCommentReaction, deleteComment, deleteReply,
} from './interactions.js';
import {
  adminNotifications, adminNotificationSend,
  adminAuthEvents, adminDashboardOverview, adminAnalyticsOverview, adminCloudflareWorkerMetrics, adminRetryFailedNotificationPushes,
  adminModerationInbox, adminModerationFeedbackUpdate, adminModerationChatReportUpdate, adminSetStudentModerator,
  submitStudentFeedback, submitStudentChatReport, adminEinoUsage, adminEinoIndexQueue, adminRoute,
} from './admin.js';
import { adminImportPreview, adminImportCommit } from './admin_imports.js';
import { adminDriveSync, adminDriveSyncStatus, adminDriveCreateFolder, adminDriveRenameItem, adminDriveUploadPdf, adminExams } from './drive.js';
import { dispatchPushNotifications } from './notification_dispatch.js';
import { cleanupOperationalData } from './maintenance.js';
import {
  eino, einoCapabilities, einoModels, einoMemoryList, einoMemoryCreate, einoMemoryUpdate, einoMemoryDelete, adminIndexMaterialPdf,
  einoConversationCreate, einoConversationList, einoConversationMessages, einoConversationMessageAppend, einoConversationDelete,
  einoVision, einoOcr, einoStt, einoTts, einoLongSummary, einoFileAnalysis, einoImage, processPendingEinoMaterialIndexes,
  einoLearningProgress, einoLearningEventCreate, einoLearningRemedialQuiz, einoQuizCreate, einoQuizGenerateFromFile, einoQuizList, einoQuizSubmit, einoMathCheck, einoEngineeringCalculate, einoConversationExport,
} from './eino.js';

export default {
  async scheduled(controller, env, ctx) {
    // Daily maintenance removes only expired sessions and bounded operational
    // telemetry/rate-limit rows. Academic and user-generated records are kept.
    if (controller?.cron === '0 2 * * *') {
      try {
        const cleanup = await cleanupOperationalData(env);
        logEvent('info', 'operational_data_cleanup_completed', {
          component: 'maintenance', operation: 'daily_cleanup',
          processed: cleanup.deletedRows, count: cleanup.tablesProcessed,
        });
      } catch (error) {
        logEvent('error', 'operational_data_cleanup_failed', {
          component: 'maintenance', operation: 'daily_cleanup', errorName: error?.name || 'Error',
        });
      }
    }

    // The existing scheduler DO also drains durable Eino jobs. Re-arm it every
    // minute so newly queued work is picked up even after Worker restarts.
    if (controller?.cron === '* * * * *' && env.SCHEDULER) {
      const scheduler = env.SCHEDULER.get(env.SCHEDULER.idFromName('main'));
      ctx.waitUntil(scheduler.fetch('https://scheduler/reschedule', { method: 'POST' })
        .catch((e) => logEvent('error', 'scheduler_minute_recovery_failed', { component: 'scheduler', errorName: e?.name || 'Error' })));
    }

    // Hourly recovery re-arms the existing Durable Object alarm after deploys
    // or configuration changes. Normal admin writes also trigger rescheduling.
    if (controller?.cron === '0 * * * *' && env.SCHEDULER) {
      const scheduler = env.SCHEDULER.get(env.SCHEDULER.idFromName('main'));
      ctx.waitUntil(scheduler.fetch('https://scheduler/reschedule', { method: 'POST' })
        .catch((e) => logEvent('error', 'scheduler_hourly_recovery_failed', { component: 'scheduler', errorName: e?.name || 'Error' })));
    }
    try {
      const result = await dispatchPushNotifications(env, 40);
      logEvent('info', 'push_dispatch_completed', { component: 'notifications', processed: result.processed, delivered: result.delivered, retried: result.retried, disabled: result.disabled, skipped: Boolean(result.skipped) });
    } catch (error) {
      logEvent('error', 'push_dispatch_failed', { component: 'notifications', errorName: error?.name || 'Error' });
    }
    try {
      const indexing = await processPendingEinoMaterialIndexes(env, 1);
      logEvent('info', 'eino_pdf_index_queue_completed', { component: 'eino', processed: indexing.processed, delivered: Array.isArray(indexing.results) ? indexing.results.filter((item) => item.status === 'done').length : 0, retried: Array.isArray(indexing.results) ? indexing.results.filter((item) => item.status === 'retry').length : 0 });
    } catch (error) {
      logEvent('error', 'eino_pdf_index_queue_failed', { component: 'eino', errorName: error?.name || 'Error' });
    }
  },
  async fetch(request, env, executionCtx) {
    const response = await (async () => {
    const requestId = crypto.randomUUID();
    const requestOrigin = request.headers.get('Origin') || '';
    const allowedOrigins = String(env.ALLOWED_ORIGINS || '').split(',').map(v => v.trim()).filter(Boolean);
    const origin = requestOrigin && allowedOrigins.includes(requestOrigin) ? requestOrigin : '';
    const cors = {
      ...(origin ? { 'access-control-allow-origin': origin, 'vary': 'Origin' } : {}),
      'access-control-allow-methods': 'GET,POST,PATCH,DELETE,OPTIONS',
      'access-control-allow-headers': 'Content-Type, Authorization, X-Request-Id, Range, If-Range',
      'access-control-expose-headers': 'Accept-Ranges, Content-Range, ETag, Last-Modified',
      'access-control-max-age': '86400',
    };

    if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors });

    try {
      const url = new URL(request.url);
      const base = '/api/v1';
      if (!url.pathname.startsWith(base)) return error('NOT_FOUND', 'المسار غير موجود.', 404, requestId, cors);

      const path = url.pathname.slice(base.length) || '/';
      const ctx = { request, env, url, path, requestId, cors, executionCtx };

      if (request.method === 'GET' && path === '/health') return health(ctx);
      if (request.method === 'GET' && path === '/version') return publicVersion(ctx);
      if (request.method === 'GET' && path === '/app/update') return appUpdate(ctx);

      if (request.method === 'GET' && (
        path === '/' || path === '/news' || path === '/announcements' ||
        path === '/events' || path === '/achievements'
      )) {
        const actionMap = {
          '/news': 'news',
          '/announcements': 'announcements',
          '/events': 'events',
          '/achievements': 'achievements',
        };
        const action = actionMap[path] || String(url.searchParams.get('action') || '').trim().toLowerCase();
        if (['news', 'announcements', 'events', 'achievements'].includes(action)) {
          return publicList(ctx, action);
        }
      }

      if (request.method === 'GET' && path === '/public/news') return publicList(ctx, 'news');
      if (request.method === 'GET' && path === '/public/announcements') return publicList(ctx, 'announcements');
      if (request.method === 'GET' && path === '/public/events') return publicList(ctx, 'events');
      if (request.method === 'GET' && path === '/public/activities') return publicList(ctx, 'events');
      if (request.method === 'GET' && /^\/public\/students\/[^/]+$/.test(path)) return publicStudentProfile(ctx, decodeURIComponent(path.split('/')[3]));
      if (request.method === 'GET' && path === '/public/achievements') return publicList(ctx, 'achievements');
      if (request.method === 'GET' && /^\/public\/(news|events|activities|achievements)\/[^/]+$/.test(path)) return publicContentDetail(ctx);
      if (request.method === 'GET' && path === '/public/settings') return publicSettings(ctx);
      if (request.method === 'GET' && path === '/public/materials') return publicMaterials(ctx);
      if (request.method === 'GET' && path === '/market/items') return publicMarketItems(ctx);
      if (request.method === 'GET' && /^\/media\//.test(path)) return mediaGet(ctx);

      if (path === '/auth/login' && request.method === 'POST') return login(ctx);
      if (path === '/auth/register' && request.method === 'POST') return registerStudent(ctx);
      if (path === '/auth/change-password' && request.method === 'POST') return studentChangePassword(ctx);
      if (path === '/auth/forgot-password' && request.method === 'POST') return forgotStudentPassword(ctx);
      if (path === '/auth/reset-password' && request.method === 'POST') return resetStudentPassword(ctx);
      if (path === '/auth/staff/login' && request.method === 'POST') return staffLogin(ctx);
      if (path === '/auth/staff/bootstrap' && request.method === 'POST') return staffBootstrap(ctx);
      if (path === '/auth/staff/me' && request.method === 'GET') return staffMe(ctx);
      if (path === '/auth/staff/profile' && request.method === 'PATCH') return staffUpdateProfile(ctx);
      if (path === '/auth/staff/change-password' && request.method === 'POST') return staffChangePassword(ctx);
      if (path === '/auth/refresh' && request.method === 'POST') return refresh(ctx);
      if (path === '/auth/logout' && request.method === 'POST') return logout(ctx);
      if (path === '/auth/me' && request.method === 'GET') return authMe(ctx);

      if (path === '/student/me' && request.method === 'GET') return studentMe(ctx);
      if (path === '/student/profile' && request.method === 'GET') return studentMe(ctx);
      if (path === '/student/profile' && request.method === 'PATCH') return studentProfileUpdate(ctx);
      if (path === '/student/profile/avatar' && request.method === 'POST') return studentProfileAvatarUpload(ctx);
      if ((path === '/student/feedback' || path === '/feedback') && request.method === 'POST') return submitStudentFeedback(ctx);
      if (path === '/usage/events' && request.method === 'POST') return recordUsageEvent(ctx);
      if (path === '/chat/messages/batch' && request.method === 'POST') return createPublicChatMessagesBatch(ctx);
      if (path === '/chat/messages' && request.method === 'GET') return publicChatMessages(ctx);
      if (path === '/chat/messages' && request.method === 'POST') return createPublicChatMessage(ctx);
      if (/^\/chat\/messages\/[^/]+\/report$/.test(path) && request.method === 'POST') return reportPublicChatMessage(ctx, decodeURIComponent(path.split('/')[3]));
      if (/^\/chat\/messages\/[^/]+$/.test(path) && request.method === 'DELETE') return deleteOwnPublicChatMessage(ctx, decodeURIComponent(path.split('/')[3]));
      if (path === '/student/chat-reports' && request.method === 'POST') return submitStudentChatReport(ctx);
      if (path === '/student/semester' && request.method === 'POST') return updateStudentSemester(ctx);
      if (path === '/student/stats' && request.method === 'GET') return studentStats(ctx);
      if (path === '/student/notifications' && request.method === 'GET') return studentNotifications(ctx);
      if (path === '/student/notification-preferences' && request.method === 'GET') return studentNotificationPreferencesGet(ctx);
      if (path === '/student/notification-preferences' && request.method === 'PATCH') return studentNotificationPreferencesUpdate(ctx);
      if (path === '/student/notifications/read' && request.method === 'POST') return studentNotificationRead(ctx);
      if (/^\/student\/notifications\/(?!device$)[^/]+$/.test(path) && request.method === 'DELETE') return studentNotificationDelete(ctx, decodeURIComponent(path.split('/')[3]));
      if (path === '/student/notifications/device' && request.method === 'POST') return registerNotificationDevice(ctx);
      if (path === '/student/notifications/device' && request.method === 'DELETE') return unregisterNotificationDevice(ctx);

      if (path === '/semesters' && request.method === 'GET') return semesters(ctx);
      if (path === '/departments' && request.method === 'GET') return departments(ctx);
      if (path === '/subjects' && request.method === 'GET') return subjects(ctx);
      if (path === '/materials' && request.method === 'GET') return materials(ctx);
      if (path === '/exams' && request.method === 'GET') return exams(ctx);
      if (/^\/materials\/[^/]+\/file$/.test(path) && request.method === 'GET') return materialFile(ctx, path.split('/')[2]);
      if (/^\/materials\/[^/]+$/.test(path) && request.method === 'GET') return materialById(ctx, path.split('/')[2]);
      if (path === '/schedule' && request.method === 'GET') return schedule(ctx);

      if (path === '/progress' && request.method === 'GET') return progress(ctx);
      if (path === '/xp' && request.method === 'GET') return xp(ctx);
      if (path === '/badges' && request.method === 'GET') return badges(ctx);
      if (/^\/materials\/[^/]+\/progress$/.test(path) && request.method === 'POST') {
        return materialProgress(ctx, path.split('/')[2]);
      }

      if (/^\/content\/[^/]+\/[^/]+\/comments$/.test(path) && request.method === 'GET') return comments(ctx);
      if (/^\/content\/[^/]+\/[^/]+\/comments$/.test(path) && request.method === 'POST') return createComment(ctx);
      if (/^\/comments\/[^/]+\/replies$/.test(path) && request.method === 'GET') return replies(ctx);
      if (/^\/comments\/[^/]+\/replies$/.test(path) && request.method === 'POST') return createReply(ctx);
      if (/^\/content\/[^/]+\/[^/]+\/reactions$/.test(path) && request.method === 'POST') return reaction(ctx);
      if (/^\/content\/[^/]+\/[^/]+\/reactions$/.test(path) && request.method === 'DELETE') return removeReaction(ctx);
      if (/^\/comments\/[^/]+\/reactions$/.test(path) && request.method === 'POST') return commentReaction(ctx);
      if (/^\/comments\/[^/]+\/reactions$/.test(path) && request.method === 'DELETE') return removeCommentReaction(ctx);
      if (/^\/comments\/[^/]+$/.test(path) && request.method === 'DELETE') return deleteComment(ctx, path.split('/')[2]);
      if ((/^\/comment-replies\/[^/]+$/.test(path) || /^\/replies\/[^/]+$/.test(path)) && request.method === 'DELETE') return deleteReply(ctx, path.split('/')[2]);

      if (/^\/admin\/eino\/materials\/[^/]+\/index$/.test(path) && request.method === 'POST') return adminIndexMaterialPdf(ctx, path.split('/')[4]);
      const importRoute = /^\/admin\/imports\/(students|schedules)\/(preview|commit)$/.exec(path);
      if (importRoute && request.method === 'POST') {
        return importRoute[2] === 'preview'
          ? adminImportPreview(ctx, importRoute[1])
          : adminImportCommit(ctx, importRoute[1]);
      }
      if (path === '/admin/eino/index-queue' && request.method === 'GET') return adminEinoIndexQueue(ctx);
      if (path === '/admin/exams' && (request.method === 'GET' || request.method === 'POST')) return adminExams(ctx);
      if (path === '/admin/drive/sync' && request.method === 'POST') return adminDriveSync(ctx);
      if (path === '/admin/drive/folders' && request.method === 'POST') return adminDriveCreateFolder(ctx);
      if (/^\/admin\/drive\/items\/[^/]+$/.test(path) && request.method === 'PATCH') return adminDriveRenameItem(ctx, path.split('/')[4]);
      if (path === '/admin/drive/files' && request.method === 'POST') return adminDriveUploadPdf(ctx);
      if (path === '/admin/drive/sync-status' && request.method === 'GET') return adminDriveSyncStatus(ctx);
      if (path === '/admin/media' && request.method === 'POST') return adminMediaUpload(ctx);
      if (path === '/admin/notifications' && request.method === 'GET') return adminNotifications(ctx);
      if (path === '/admin/notifications/send' && request.method === 'POST') return adminNotificationSend(ctx, null);
      if (path === '/admin/security/auth-events' && request.method === 'GET') return adminAuthEvents(ctx);
      if (/^\/admin\/students\/[^/]+\/moderator$/.test(path) && request.method === 'PATCH') return adminSetStudentModerator(ctx, path.split('/')[3]);
      if (path === '/admin/moderation/inbox' && request.method === 'GET') return adminModerationInbox(ctx);
      if (/^\/admin\/moderation\/feedback\/[^/]+$/.test(path) && request.method === 'PATCH') return adminModerationFeedbackUpdate(ctx, path.split('/')[4]);
      if (/^\/admin\/moderation\/chat-reports\/[^/]+$/.test(path) && request.method === 'PATCH') return adminModerationChatReportUpdate(ctx, path.split('/')[4]);
      if (path === '/admin/dashboard/overview' && request.method === 'GET') return adminDashboardOverview(ctx);
      if (path === '/admin/analytics/overview' && request.method === 'GET') return adminAnalyticsOverview(ctx);
      if (path === '/admin/analytics/cloudflare-worker' && request.method === 'GET') return adminCloudflareWorkerMetrics(ctx);
      if (path === '/admin/notifications/dispatch/retry-failed' && request.method === 'POST') return adminRetryFailedNotificationPushes(ctx);
      if (path === '/admin/security/eino-usage' && request.method === 'GET') return adminEinoUsage(ctx);
      if (path.startsWith('/admin/')) return adminRoute(ctx);

      if (path === '/eino/chat' && request.method === 'POST') return eino(ctx);
      if (path === '/eino/chat/stream' && request.method === 'POST') return eino(ctx);
      if (path === '/eino/chats' && request.method === 'POST') return einoConversationCreate(ctx);
      if (path === '/eino/chats' && request.method === 'GET') return einoConversationList(ctx);
      if (/^\/eino\/jobs\/[^/]+$/.test(path) && request.method === 'GET') return einoJobStatus(ctx, decodeURIComponent(path.split('/')[3]));
      if (/^\/eino\/chats\/[^/]+\/messages$/.test(path) && request.method === 'GET') return einoConversationMessages(ctx, decodeURIComponent(path.split('/')[3]));
      if (/^\/eino\/chats\/[^/]+\/messages$/.test(path) && request.method === 'POST') return einoConversationMessageAppend(ctx, decodeURIComponent(path.split('/')[3]));
      if (/^\/eino\/chats\/[^/]+$/.test(path) && request.method === 'DELETE') return einoConversationDelete(ctx, decodeURIComponent(path.split('/')[3]));
      if (path === '/eino/learning/progress' && request.method === 'GET') return einoLearningProgress(ctx);
      if (path === '/eino/learning/events' && request.method === 'POST') return einoLearningEventCreate(ctx);
      if (path === '/eino/learning/remedial-quiz' && request.method === 'POST') return einoLearningRemedialQuiz(ctx);
      if (path === '/eino/quizzes' && request.method === 'GET') return einoQuizList(ctx);
      if (path === '/eino/quizzes' && request.method === 'POST') return einoQuizCreate(ctx);
      if (path === '/eino/quizzes/generate-from-file' && request.method === 'POST') return einoQuizGenerateFromFile(ctx);
      if (/^\/eino\/quizzes\/[^/]+\/submit$/.test(path) && request.method === 'POST') return einoQuizSubmit(ctx, decodeURIComponent(path.split('/')[3]));
      if (path === '/eino/math/check' && request.method === 'POST') return einoMathCheck(ctx);
      if (path === '/eino/math/advanced' && request.method === 'POST') return einoMathAdvanced(ctx);
      if (path === '/eino/engineering/calculate' && request.method === 'POST') return einoEngineeringCalculate(ctx);
      if (/^\/eino\/chats\/[^/]+\/export$/.test(path) && request.method === 'GET') return einoConversationExport(ctx, decodeURIComponent(path.split('/')[3]));
      if (path === '/eino/capabilities' && request.method === 'GET') return einoCapabilities(ctx);
      if (path === '/eino/models' && request.method === 'GET') return einoModels(ctx);
      if (path === '/eino/memory' && request.method === 'GET') return einoMemoryList(ctx);
      if (path === '/eino/memory' && request.method === 'POST') return einoMemoryCreate(ctx);
      if (/^\/eino\/memory\/[^/]+$/.test(path) && request.method === 'POST') return einoMemoryUpdate(ctx, decodeURIComponent(path.split('/')[3]));
      if (/^\/eino\/memory\/[^/]+$/.test(path) && request.method === 'DELETE') return einoMemoryDelete(ctx, decodeURIComponent(path.split('/')[3]));
      if (path === '/eino/vision' && request.method === 'POST') return einoVision(ctx);
      if (path === '/eino/ocr' && request.method === 'POST') return einoOcr(ctx);
      if (path === '/eino/stt' && request.method === 'POST') return einoStt(ctx);
      if (path === '/eino/tts' && request.method === 'POST') return einoTts(ctx);
      if (path === '/eino/long-summary' && request.method === 'POST') return einoLongSummary(ctx);
      if (path === '/eino/file-analysis' && request.method === 'POST') return einoFileAnalysis(ctx);
      if (path === '/eino/image' && request.method === 'POST') return einoImage(ctx);

      return error('NOT_FOUND', 'المسار غير موجود.', 404, requestId, cors);
    } catch (e) {
      logEvent('error', 'api_request_failed', { requestId, component: 'api', errorName: e?.name || 'Error', errorCode: e?.code || 'UNHANDLED_EXCEPTION' });
      return databaseErrorResponse(e, requestId, cors);
    }
    })();

    const url = new URL(request.url);
    const base = '/api/v1';
    const path = url.pathname.startsWith(base) ? (url.pathname.slice(base.length) || '/') : '';
    const schedulerRelevantWrite = ['POST', 'PUT', 'PATCH', 'DELETE'].includes(request.method)
      && /^\/admin\/(news|achievements|announcements|notifications)(\/|$)/.test(path)
      && response.status < 400;
    if (schedulerRelevantWrite && env.SCHEDULER && executionCtx?.waitUntil) {
      const scheduler = env.SCHEDULER.get(env.SCHEDULER.idFromName('main'));
      executionCtx.waitUntil(scheduler.fetch('https://scheduler/reschedule', { method: 'POST' })
        .catch((e) => logEvent('error', 'scheduler_reschedule_failed', { requestId: response.headers.get('x-request-id'), component: 'scheduler', errorName: e?.name || 'Error' })));
    }
    return response;
  },
};
