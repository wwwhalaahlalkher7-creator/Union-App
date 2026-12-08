/** Shared bounded queue helpers for academic PDF indexing. */

export function einoPdfIndexLimits(env = {}) {
  const bounded = (value, fallback, max) => {
    const parsed = Number.parseInt(String(value ?? ''), 10);
    return Number.isSafeInteger(parsed) && parsed >= 0 ? Math.min(max, parsed) : fallback;
  };
  return {
    dailyPages: bounded(env.EINO_PDF_INDEX_DAILY_PAGE_LIMIT, 120, 100000),
    dailyDocuments: bounded(env.EINO_PDF_INDEX_DAILY_DOCUMENT_LIMIT, 12, 10000),
    queueMax: bounded(env.EINO_PDF_INDEX_QUEUE_MAX, 500, 10000),
    batchSize: Math.max(1, Math.min(2, bounded(env.EINO_PDF_INDEX_BATCH_SIZE, 1, 2))),
  };
}

export function utcDayKey(now = new Date()) {
  return now.toISOString().slice(0, 10);
}

export async function getEinoPdfIndexDailyUsage(env, dayKey = utcDayKey()) {
  const row = await env.DB.prepare(`SELECT usage_date AS day, pages_processed AS pagesProcessed,
      documents_processed AS documentsProcessed, characters_extracted AS charactersExtracted
    FROM eino_pdf_index_daily_usage WHERE usage_date=? LIMIT 1`).bind(dayKey).first();
  return {
    day: dayKey,
    pagesProcessed: Number(row?.pagesProcessed || 0),
    documentsProcessed: Number(row?.documentsProcessed || 0),
    charactersExtracted: Number(row?.charactersExtracted || 0),
  };
}

/**
 * Enqueue one material without allowing unbounded growth. A full queue keeps a
 * visible failed row so administrators can retry it after capacity is freed.
 */
export async function enqueueEinoMaterialIndex(env, materialId, sourceModifiedAt = null, { priority = 0, allowProcessingRefresh = true } = {}) {
  const id = String(materialId || '').trim();
  if (!id) return { queued: false, reason: 'invalid_material' };
  const limits = einoPdfIndexLimits(env);
  const existing = await env.DB.prepare('SELECT material_id AS materialId, status FROM eino_material_index_queue WHERE material_id=? LIMIT 1').bind(id).first();
  const depth = await env.DB.prepare("SELECT COUNT(*) AS count FROM eino_material_index_queue WHERE status IN ('queued','processing')").first();
  const atCapacity = Number(depth?.count || 0) >= limits.queueMax;
  if (existing?.status === 'processing') {
    if (!allowProcessingRefresh) return { queued: false, reason: 'already_processing' };
    // Drive may report a new revision while the old one is being OCR'd. Keep the
    // lease intact but update the target revision; the worker will detect the
    // mismatch and leave the row queued for a fresh pass.
    await env.DB.prepare("UPDATE eino_material_index_queue SET source_modified_at=?, priority=MAX(priority,?) WHERE material_id=? AND status='processing'")
      .bind(sourceModifiedAt, Math.max(0, Math.min(100, Number(priority) || 0)), id).run();
    return { queued: true, processing: true, depth: Number(depth?.count || 0), limit: limits.queueMax };
  }
  // Updating an already queued row does not grow the queue; keep it queued even
  // when the queue is exactly at capacity.
  if (atCapacity && existing?.status !== 'queued') {
    if (existing) {
      await env.DB.prepare(`UPDATE eino_material_index_queue SET status='failed',last_error='Queue capacity reached; retry after capacity is available.',updated_at=CURRENT_TIMESTAMP,finished_at=CURRENT_TIMESTAMP WHERE material_id=?`)
        .bind(id).run();
    } else {
      await env.DB.prepare(`INSERT INTO eino_material_index_queue
        (material_id,source_modified_at,status,attempts,last_error,queued_at,updated_at,finished_at,priority)
        VALUES (?,?,'failed',0,'Queue capacity reached; retry after capacity is available.',CURRENT_TIMESTAMP,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP,?)
        ON CONFLICT(material_id) DO NOTHING`).bind(id, sourceModifiedAt, Math.max(0, Math.min(100, Number(priority) || 0))).run();
    }
    return { queued: false, reason: 'queue_full', depth: Number(depth?.count || 0), limit: limits.queueMax };
  }
  await env.DB.prepare(`INSERT INTO eino_material_index_queue
    (material_id,source_modified_at,status,attempts,last_error,queued_at,updated_at,finished_at,priority)
    VALUES (?,?,'queued',0,NULL,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP,NULL,?)
    ON CONFLICT(material_id) DO UPDATE SET
      source_modified_at=excluded.source_modified_at,
      status='queued', attempts=0, last_error=NULL,
      queued_at=CURRENT_TIMESTAMP, updated_at=CURRENT_TIMESTAMP,
      finished_at=NULL, priority=MAX(eino_material_index_queue.priority, excluded.priority)`)
    .bind(id, sourceModifiedAt, Math.max(0, Math.min(100, Number(priority) || 0))).run();
  return { queued: true, depth: Number(depth?.count || 0) + (existing ? 0 : 1), limit: limits.queueMax };
}
