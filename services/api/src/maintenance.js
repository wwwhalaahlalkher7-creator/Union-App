/**
 * Bounded cleanup for operational data that is safe to regenerate or that has
 * a documented short retention window. User content, academic progress,
 * moderation history and audit records are intentionally never deleted here.
 */
const CLEANUP_BATCH_SIZE = 500;

const CLEANUP_STATEMENTS = [
  {
    name: 'expired_sessions',
    sql: `DELETE FROM sessions WHERE rowid IN (
      SELECT rowid FROM sessions
       WHERE ((refresh_expires_at IS NOT NULL AND refresh_expires_at <= CURRENT_TIMESTAMP)
             OR (refresh_expires_at IS NULL AND expires_at <= CURRENT_TIMESTAMP))
          OR (revoked_at IS NOT NULL AND revoked_at <= datetime('now','-7 days'))
       LIMIT ?
    )`,
  },
  {
    name: 'auth_rate_limits',
    sql: `DELETE FROM auth_rate_limits WHERE rowid IN (
      SELECT rowid FROM auth_rate_limits
       WHERE window_started_at < datetime('now','-2 days') LIMIT ?
    )`,
  },
  {
    name: 'usage_events',
    sql: `DELETE FROM usage_events WHERE rowid IN (
      SELECT rowid FROM usage_events
       WHERE created_at < datetime('now','-90 days') LIMIT ?
    )`,
  },
  {
    name: 'usage_sessions',
    sql: `DELETE FROM usage_sessions WHERE rowid IN (
      SELECT rowid FROM usage_sessions
       WHERE last_seen_at < datetime('now','-90 days') LIMIT ?
    )`,
  },
  {
    name: 'eino_rate_windows',
    sql: `DELETE FROM eino_usage WHERE rowid IN (
      SELECT rowid FROM eino_usage
       WHERE window_started_at < datetime('now','-2 days') LIMIT ?
    )`,
  },
  {
    name: 'eino_daily_quotas',
    sql: `DELETE FROM eino_quota_usage WHERE rowid IN (
      SELECT rowid FROM eino_quota_usage
       WHERE bucket_started_at < datetime('now','-90 days') LIMIT ?
    )`,
  },
  {
    name: 'eino_telemetry',
    sql: `DELETE FROM eino_telemetry WHERE rowid IN (
      SELECT rowid FROM eino_telemetry
       WHERE bucket_started_at < datetime('now','-180 days') LIMIT ?
    )`,
  },
  {
    name: 'eino_provider_telemetry',
    sql: `DELETE FROM eino_provider_telemetry WHERE rowid IN (
      SELECT rowid FROM eino_provider_telemetry
       WHERE bucket_started_at < datetime('now','-180 days') LIMIT ?
    )`,
  },
  {
    name: 'eino_pdf_daily_usage',
    sql: `DELETE FROM eino_pdf_index_daily_usage WHERE rowid IN (
      SELECT rowid FROM eino_pdf_index_daily_usage
       WHERE usage_date < date('now','-90 days') LIMIT ?
    )`,
  },
  {
    name: 'eino_background_jobs',
    sql: `DELETE FROM eino_generation_jobs WHERE rowid IN (
      SELECT rowid FROM eino_generation_jobs
       WHERE created_at < datetime('now','-30 days') LIMIT ?
    )`,
  },
];

export async function cleanupOperationalData(env) {
  const statements = CLEANUP_STATEMENTS.map(({ sql }) => env.DB.prepare(sql).bind(CLEANUP_BATCH_SIZE));
  const results = await env.DB.batch(statements);
  const tables = CLEANUP_STATEMENTS.map((item, index) => ({
    table: item.name,
    deleted: Number(results?.[index]?.meta?.changes || 0),
  }));
  return {
    batchSizePerTable: CLEANUP_BATCH_SIZE,
    tablesProcessed: tables.length,
    deletedRows: tables.reduce((total, item) => total + item.deleted, 0),
    tables,
  };
}
