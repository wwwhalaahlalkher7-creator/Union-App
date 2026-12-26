import { routeText } from './providers/router.js';
import { extractEinoActionProposals } from './eino.js';
import { sendEinoCompletionPush } from './notification_dispatch.js';
import { logEvent } from './core.js';

const JOB_TIMEOUT_MS = 55_000;

/** Process one durable Eino generation. A claimed job is never automatically
 * re-run after an expired lease: provider billing may have happened before a
 * Worker interruption, so retrying blindly could charge the student twice. */
export async function processPendingEinoJobs(env, limit = 1) {
  const now = new Date().toISOString();
  // Expired running jobs are terminalized instead of re-issued to a provider.
  await env.DB.prepare(`UPDATE eino_generation_jobs
    SET status='failed', error_code='EINO_JOB_INTERRUPTED', updated_at=CURRENT_TIMESTAMP
    WHERE status='running' AND lease_until IS NOT NULL AND datetime(lease_until)<=datetime(?)`).bind(now).run();

  // Retry transient completion pushes separately from model execution. The
  // provider is never called again merely because FCM delivery failed.
  const pendingPushes = await env.DB.prepare(`SELECT id, student_id, conversation_id
    FROM eino_generation_jobs WHERE status='completed' AND completion_push_sent_at IS NULL
      AND completion_push_attempts < 5 ORDER BY completed_at ASC LIMIT 10`).all();
  for (const item of (pendingPushes.results || [])) {
    try {
      const push = await sendEinoCompletionPush(env, item.student_id, item.id, item.conversation_id);
      if (!push?.skipped) {
        await env.DB.prepare(`UPDATE eino_generation_jobs SET completion_push_sent_at=CURRENT_TIMESTAMP,
          completion_push_attempts=completion_push_attempts+1 WHERE id=? AND completion_push_sent_at IS NULL`).bind(item.id).run();
      } else {
        await env.DB.prepare(`UPDATE eino_generation_jobs SET completion_push_attempts=completion_push_attempts+1
          WHERE id=? AND completion_push_sent_at IS NULL`).bind(item.id).run();
      }
    } catch (_) {
      await env.DB.prepare(`UPDATE eino_generation_jobs SET completion_push_attempts=completion_push_attempts+1
        WHERE id=? AND completion_push_sent_at IS NULL`).bind(item.id).run();
    }
  }

  const count = Math.max(1, Math.min(3, Number(limit) || 1));
  const processed = [];
  for (let index = 0; index < count; index += 1) {
    const candidate = await env.DB.prepare(`SELECT id FROM eino_generation_jobs
      WHERE status='pending' ORDER BY created_at ASC LIMIT 1`).first();
    if (!candidate?.id) break;
    const leaseUntil = new Date(Date.now() + JOB_TIMEOUT_MS + 10_000).toISOString();
    const claim = await env.DB.prepare(`UPDATE eino_generation_jobs
      SET status='running', attempts=attempts+1, started_at=COALESCE(started_at,CURRENT_TIMESTAMP),
          lease_until=?, updated_at=CURRENT_TIMESTAMP
      WHERE id=? AND status='pending'`).bind(leaseUntil, candidate.id).run();
    if (!claim.meta?.changes) continue;

    const job = await env.DB.prepare(`SELECT id, student_id, conversation_id, payload_json
      FROM eino_generation_jobs WHERE id=? AND status='running'`).bind(candidate.id).first();
    if (!job) continue;
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), JOB_TIMEOUT_MS);
    try {
      const payload = JSON.parse(job.payload_json);
      const result = await routeText(env, {
        model: payload.model || undefined,
        dataClassification: 'private',
        messages: payload.messages,
        temperature: 0.4,
        maxTokens: payload.maxTokens,
        signal: controller.signal,
      });
      const parsed = extractEinoActionProposals(result.answer, {
        availableUnreadNotificationIds: payload.availableUnreadNotificationIds || [],
        userMessage: payload.userMessage || '',
      });
      const answerText = String(parsed.message || '').trim().slice(0, 4000) || 'لم أتمكن من صياغة إجابة مكتملة. يمكنك إعادة المحاولة.';
      const response = {
        message: answerText,
        actions: parsed.actions,
        provider: result.provider,
        model: result.model,
        sources: payload.academicSources || [],
        webSources: payload.webResearchSources || [],
        grounding: (payload.academicSources || []).length ? { type: 'academic_pdf', sourceCount: payload.academicSources.length } : null,
        routing: {
          capability: 'text',
          candidates: result.reliability?.candidates || [],
          selected: `${result.provider}:${result.route?.model || result.model}`,
          fallback: result.reliability?.fallback || false,
        },
        reliability: result.reliability || null,
      };
      await env.DB.batch([
        env.DB.prepare(`INSERT OR IGNORE INTO eino_messages (id, conversation_id, role, content, sequence)
          VALUES (?, ?, 'assistant', ?, (SELECT COALESCE(MAX(sequence),0)+1 FROM eino_messages WHERE conversation_id=?))`)
          .bind(`${job.id}:1-assistant`, job.conversation_id, answerText.slice(0, 4000), job.conversation_id),
        env.DB.prepare(`UPDATE eino_conversations SET updated_at=CURRENT_TIMESTAMP WHERE id=? AND student_id=?`)
          .bind(job.conversation_id, job.student_id),
        env.DB.prepare(`UPDATE eino_generation_jobs SET status='completed', result_json=?, error_code=NULL,
          completed_at=CURRENT_TIMESTAMP, lease_until=NULL, updated_at=CURRENT_TIMESTAMP
          WHERE id=? AND status='running'`).bind(JSON.stringify(response), job.id),
      ]);
      const finalState = await env.DB.prepare('SELECT status FROM eino_generation_jobs WHERE id=?').bind(job.id).first();
      processed.push({ id: job.id, status: finalState?.status || 'unknown' });
    } catch (error) {
      const code = error?.name === 'AbortError' ? 'EINO_TIMEOUT' : 'EINO_PROVIDER_ERROR';
      await env.DB.prepare(`UPDATE eino_generation_jobs SET status='failed', error_code=?, lease_until=NULL,
        updated_at=CURRENT_TIMESTAMP WHERE id=? AND status='running'`).bind(code, job.id).run();
      processed.push({ id: job.id, status: 'failed', code });
      logEvent('error', 'eino_background_job_failed', { component: 'eino_jobs', code, provider: error?.provider || null });
    } finally {
      clearTimeout(timeout);
    }
  }
  return { processed: processed.length, results: processed };
}

export async function einoJobStatus(ctx, id) {
  const { auth } = await import('./auth.js');
  const session = await auth(ctx, false);
  const studentId = session?.session?.student_id;
  if (!studentId) return (await import('./core.js')).error('AUTH_REQUIRED', 'يلزم تسجيل الدخول.', 401, ctx.requestId, ctx.cors);
  const job = await ctx.env.DB.prepare(`SELECT id, conversation_id AS conversationId, status,
      result_json AS result, error_code AS errorCode, created_at AS createdAt,
      completed_at AS completedAt
    FROM eino_generation_jobs WHERE id=? AND student_id=? LIMIT 1`).bind(id, studentId).first();
  if (!job) return (await import('./core.js')).error('EINO_JOB_NOT_FOUND', 'المهمة غير موجودة.', 404, ctx.requestId, ctx.cors);
  let result = null;
  try { result = job.result ? JSON.parse(job.result) : null; } catch (_) {}
  return (await import('./core.js')).ok(ctx, { ...job, result, errorCode: job.errorCode || null });
}
