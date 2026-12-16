import { ok, error, parseJson, queryAll, queryOne, clampInt } from './core.js';
import { studentAuth } from './auth.js';
import { mediaUrlFor } from './media.js';

const MAX_BODY = 1000;
const MAX_SEND_BATCH = 5;
const MAX_MESSAGES_PER_WINDOW = 5;
const SELECT_MESSAGE = `SELECT m.id, m.sequence AS sequence, m.student_id AS studentId, s.full_name AS fullName,
  s.profile_avatar_key AS profileAvatarKey,
  s.department_id AS departmentId, d.name_ar AS departmentName,
  s.current_semester_id AS semesterId, se.name_ar AS semesterName,
  m.body, m.created_at AS createdAt, m.updated_at AS updatedAt,
  m.reply_to_message_id AS replyToMessageId,
  rm.body AS replyToBody, rs.full_name AS replyToFullName, rm.student_id AS replyToStudentId
  FROM public_chat_messages m JOIN students s ON s.id=m.student_id
  LEFT JOIN departments d ON d.id=s.department_id
  LEFT JOIN semesters se ON se.id=s.current_semester_id
  LEFT JOIN public_chat_messages rm ON rm.id=m.reply_to_message_id AND rm.status='visible'
  LEFT JOIN students rs ON rs.id=rm.student_id`;


export function serializeChatMessage(ctx, row) {
  if (!row) return row;
  const { profileAvatarKey, ...message } = row;
  return {
    ...message,
    avatarUrl: profileAvatarKey ? mediaUrlFor(ctx, profileAvatarKey) : null,
  };
}

export async function publicChatMessages(ctx) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  const limit = clampInt(ctx.url.searchParams.get('limit'), 50, 1, 100);
  const before = String(ctx.url.searchParams.get('before') || '').trim();
  const after = String(ctx.url.searchParams.get('after') || '').trim();
  const around = String(ctx.url.searchParams.get('around') || '').trim();
  let rows;
  if (around) {
    if (around.length > 128) return error('CHAT_CURSOR_INVALID', 'تعذر تحميل الرسائل المطلوبة.', 400, ctx.requestId, ctx.cors);
    const anchor = await queryOne(ctx.env, 'SELECT sequence FROM public_chat_messages WHERE id=?', around);
    if (!anchor) return error('CHAT_MESSAGE_NOT_FOUND', 'الرسالة المطلوبة لم تعد متاحة.', 404, ctx.requestId, ctx.cors);
    const beforeLimit = Math.max(1, Math.floor(limit / 2));
    const beforeRows = await queryAll(ctx.env, `${SELECT_MESSAGE} WHERE m.status='visible' AND m.sequence < ? ORDER BY m.sequence DESC LIMIT ?`, anchor.sequence, beforeLimit);
    const afterRows = await queryAll(ctx.env, `${SELECT_MESSAGE} WHERE m.status='visible' AND m.sequence >= ? ORDER BY m.sequence ASC LIMIT ?`, anchor.sequence, Math.max(1, limit - beforeRows.length));
    rows = [...beforeRows.reverse(), ...afterRows];
  } else if (before) {
    if (before.length > 128) return error('CHAT_CURSOR_INVALID', 'تعذر تحميل الرسائل السابقة.', 400, ctx.requestId, ctx.cors);
    const cursor = await queryOne(ctx.env, 'SELECT sequence FROM public_chat_messages WHERE id=?', before);
    if (!cursor) return error('CHAT_CURSOR_INVALID', 'تعذر تحميل الرسائل السابقة.', 400, ctx.requestId, ctx.cors);
    rows = await queryAll(ctx.env, `${SELECT_MESSAGE} WHERE m.status='visible' AND m.sequence < ? ORDER BY m.sequence DESC LIMIT ?`, cursor.sequence, limit);
    rows.reverse();
  } else if (after) {
    if (after.length > 128) return error('CHAT_CURSOR_INVALID', 'تعذر تحميل الرسائل الجديدة.', 400, ctx.requestId, ctx.cors);
    const cursor = await queryOne(ctx.env, 'SELECT sequence FROM public_chat_messages WHERE id=?', after);
    if (!cursor) return error('CHAT_CURSOR_INVALID', 'تعذر تحميل الرسائل الجديدة.', 400, ctx.requestId, ctx.cors);
    rows = await queryAll(ctx.env, `${SELECT_MESSAGE} WHERE m.status='visible' AND m.sequence > ? ORDER BY m.sequence ASC LIMIT ?`, cursor.sequence, limit);
  } else {
    rows = await queryAll(ctx.env, `${SELECT_MESSAGE} WHERE m.status='visible' ORDER BY m.sequence DESC LIMIT ?`, limit);
    rows.reverse();
  }
  return ok(ctx, rows.map((row) => serializeChatMessage(ctx, row)), { count: rows.length, limit, hasMore: rows.length === limit });
}

async function createChatMessages(ctx, inputMessages, { batch = false } = {}) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  if (!Array.isArray(inputMessages) || inputMessages.length < 1 || inputMessages.length > (batch ? MAX_SEND_BATCH : 1)) {
    return error('CHAT_BATCH_INVALID', 'تعذر تجهيز الرسائل للإرسال.', 400, ctx.requestId, ctx.cors);
  }

  const normalized = [];
  const ids = new Set();
  for (const raw of inputMessages) {
    const item = raw && typeof raw === 'object' && !Array.isArray(raw) ? raw : {};
    const body = String(item.body ?? '').replace(/\r\n?/g, '\n').trim();
    const replyTo = String(item.replyToMessageId ?? '').trim();
    const id = String(item.id ?? item.clientMessageId ?? '').trim() || crypto.randomUUID();
    if (!/^[A-Za-z0-9_-]{16,128}$/.test(id) || ids.has(id)) {
      return error('CHAT_MESSAGE_ID_INVALID', 'معرّف الرسالة غير صالح.', 400, ctx.requestId, ctx.cors);
    }
    ids.add(id);
    if (!body) return error('CHAT_MESSAGE_EMPTY', 'اكتب رسالة أولًا.', 400, ctx.requestId, ctx.cors);
    if (body.length > MAX_BODY || /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/.test(body)) {
      return error('CHAT_MESSAGE_INVALID', 'الرسالة أطول من الحد المسموح أو تحتوي محارف غير مدعومة.', 400, ctx.requestId, ctx.cors);
    }
    if (replyTo && replyTo.length > 128) return error('CHAT_REPLY_TARGET_INVALID', 'الرسالة المراد الرد عليها غير صالحة.', 400, ctx.requestId, ctx.cors);
    normalized.push({ id, body, replyTo });
  }

  // The client-generated message id is also the idempotency key. A retry after
  // a timeout therefore returns the original row instead of inserting a copy.
  const fresh = [];
  const idsSql = normalized.map(() => '?').join(', ');
  const priorRows = await queryAll(ctx.env,
    `SELECT id, student_id AS studentId, body, reply_to_message_id AS replyToMessageId, status FROM public_chat_messages WHERE id IN (${idsSql})`,
    ...normalized.map((item) => item.id));
  const priorById = new Map(priorRows.map((row) => [row.id, row]));
  for (const item of normalized) {
    const prior = priorById.get(item.id);
    if (!prior) {
      fresh.push(item);
      continue;
    }
    if (prior.studentId !== a.session.student_id || prior.body !== item.body || (prior.replyToMessageId || '') !== item.replyTo) {
      return error('CHAT_MESSAGE_ID_CONFLICT', 'تعذر استخدام معرّف الرسالة.', 409, ctx.requestId, ctx.cors);
    }
    if (prior.status !== 'visible') {
      return error('CHAT_MESSAGE_ALREADY_REMOVED', 'هذه الرسالة لم تعد متاحة.', 409, ctx.requestId, ctx.cors);
    }
  }

  const replyIds = [...new Set(fresh.map((item) => item.replyTo).filter(Boolean))];
  if (replyIds.length) {
    const replySql = replyIds.map(() => '?').join(', ');
    const parents = await queryAll(ctx.env,
      `SELECT id FROM public_chat_messages WHERE status='visible' AND id IN (${replySql})`,
      ...replyIds);
    const validReplies = new Set(parents.map((row) => row.id));
    if (replyIds.some((id) => !validReplies.has(id))) {
      return error('CHAT_REPLY_TARGET_NOT_FOUND', 'الرسالة المراد الرد عليها لم تعد متاحة.', 404, ctx.requestId, ctx.cors);
    }
  }

  if (fresh.length) {
    const recent = await queryOne(ctx.env, "SELECT COUNT(*) AS count FROM public_chat_messages WHERE student_id=? AND created_at >= datetime('now','-15 seconds')", a.session.student_id);
    if (Number(recent?.count || 0) + fresh.length > MAX_MESSAGES_PER_WINDOW) {
      return error('CHAT_RATE_LIMITED', 'تمهل قليلًا قبل إرسال رسائل أخرى.', 429, ctx.requestId, ctx.cors);
    }
    const statements = fresh.map((item) => ctx.env.DB.prepare(`
      INSERT OR IGNORE INTO public_chat_messages (id, student_id, body, reply_to_message_id, sequence)
      VALUES (?, ?, ?, ?, (SELECT COALESCE(MAX(sequence), 0) + 1 FROM public_chat_messages))
    `).bind(item.id, a.session.student_id, item.body, item.replyTo || null));
    // D1 batches execute in order and atomically. The sequence column gives
    // every message a stable server order even when timestamps share a second.
    await ctx.env.DB.batch(statements);
  }

  const savedRows = await queryAll(ctx.env,
    `${SELECT_MESSAGE} WHERE m.id IN (${idsSql}) AND m.status='visible'`,
    ...normalized.map((item) => item.id));
  const savedById = new Map(savedRows.map((row) => [row.id, row]));
  const rows = normalized.map((item) => serializeChatMessage(ctx, savedById.get(item.id)));
  if (rows.some((row) => !row || row.studentId !== a.session.student_id)) {
    return error('CHAT_MESSAGE_SAVE_FAILED', 'تعذر حفظ الرسالة.', 503, ctx.requestId, ctx.cors);
  }
  return ok(ctx, batch ? rows : rows[0], null, 201);
}

export async function createPublicChatMessage(ctx) {
  const body = await parseJson(ctx.request) || {};
  return createChatMessages(ctx, [body]);
}

export async function createPublicChatMessagesBatch(ctx) {
  const body = await parseJson(ctx.request) || {};
  return createChatMessages(ctx, body.messages, { batch: true });
}

export async function deleteOwnPublicChatMessage(ctx, id) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  const moderator = Number(a.session.is_moderator || 0) === 1;
  const result = moderator
    ? await ctx.env.DB.prepare("UPDATE public_chat_messages SET status='deleted', updated_at=CURRENT_TIMESTAMP WHERE id=? AND status='visible'").bind(id).run()
    : await ctx.env.DB.prepare("UPDATE public_chat_messages SET status='deleted', updated_at=CURRENT_TIMESTAMP WHERE id=? AND student_id=? AND status='visible' AND created_at >= datetime('now','-12 hours')").bind(id, a.session.student_id).run();
  if (!result.meta?.changes) return error('CHAT_MESSAGE_NOT_FOUND', 'الرسالة غير موجودة أو لا يمكنك حذفها.', 404, ctx.requestId, ctx.cors);
  if (moderator) {
    await ctx.env.DB.prepare('INSERT INTO audit_logs (id,actor_type,actor_id,action,resource_type,resource_id,metadata_json) VALUES (?,?,?,?,?,?,?)')
      .bind(crypto.randomUUID(), 'student_moderator', a.session.student_id, 'moderator_delete', 'public_chat_message', id, '{}').run();
  }
  return ok(ctx, { id, deleted: true, moderated: moderator });
}

export async function reportPublicChatMessage(ctx, id) {
  const a = await studentAuth(ctx); if (a.response) return a.response;
  const message = await queryOne(ctx.env, "SELECT m.id, m.student_id, m.body, s.full_name FROM public_chat_messages m JOIN students s ON s.id=m.student_id WHERE m.id=? AND m.status='visible'", id);
  if (!message) return error('CHAT_MESSAGE_NOT_FOUND', 'الرسالة غير موجودة أو لم تعد متاحة.', 404, ctx.requestId, ctx.cors);
  if (message.student_id === a.session.student_id) return error('CHAT_REPORT_OWN_MESSAGE', 'لا يمكنك الإبلاغ عن رسالتك.', 400, ctx.requestId, ctx.cors);
  const body = await parseJson(ctx.request) || {};
  const reason = String(body.reason || '').trim();
  const details = String(body.details || '').trim().slice(0, 300) || null;
  if (!['spam','harassment','inappropriate','other'].includes(reason)) return error('CHAT_REPORT_REASON_INVALID', 'اختر سبب الإبلاغ.', 400, ctx.requestId, ctx.cors);
  const duplicate = await queryOne(ctx.env, "SELECT id FROM chat_reports WHERE reporter_student_id=? AND reported_message_id=? AND status IN ('open','reviewed') LIMIT 1", a.session.student_id, id);
  if (duplicate) return error('CHAT_ALREADY_REPORTED', 'سبق أن أبلغت عن هذه الرسالة.', 409, ctx.requestId, ctx.cors);
  const reportId = crypto.randomUUID();
  await ctx.env.DB.prepare(`INSERT INTO chat_reports (id, reporter_student_id, reported_message_id, author_name, message_body, reason, screen, status, message_status)
    VALUES (?, ?, ?, ?, ?, ?, ?, 'open', 'visible')`)
    .bind(reportId, a.session.student_id, id, message.full_name, message.body, `${reason}${details ? `: ${details}` : ''}`, 'general_chat').run();
  await ctx.env.DB.prepare(`INSERT OR IGNORE INTO student_chat_report_notifications
    (id, report_id, moderator_student_id, reported_message_id)
    SELECT lower(hex(randomblob(16))), ?, id, ? FROM students
    WHERE active=1 AND is_moderator=1 AND id<>?`)
    .bind(reportId, id, a.session.student_id).run();
  return ok(ctx, { reported: true }, null, 201);
}
