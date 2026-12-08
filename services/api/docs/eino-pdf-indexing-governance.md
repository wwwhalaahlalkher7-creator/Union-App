# Eino PDF indexing governance

Release 08 adds page-aware indexing, bounded queue admission, daily OCR accounting, and a student-facing current-page analysis action.

## Operational defaults

The Worker defaults in `wrangler.toml` are:

- `EINO_PDF_INDEX_DAILY_PAGE_LIMIT=120`
- `EINO_PDF_INDEX_DAILY_DOCUMENT_LIMIT=12`
- `EINO_PDF_INDEX_QUEUE_MAX=500`
- `EINO_PDF_INDEX_BATCH_SIZE=1`

Set either daily page or daily document limit to `0` to pause OCR processing. Set the queue maximum to `0` to reject new queue entries. Batch size is clamped to one or two jobs per scheduled run. The queue worker starts at most one PDF per minute with the shipped configuration. Manual priority is higher than automatic Drive-sync work. The queue retains failed work for visibility and manual retry.

### Page budget is a soft document-boundary cutoff

The provider reports page usage after OCR completes. Consequently, the page limit is checked before starting a document and the scheduler does not start another document after the reported usage reaches the limit. One in-flight PDF may take the total above the configured page limit. The independent document limit also applies. These limits are application-level admission controls, not a Cloudflare or provider account-wide billing cap.

## Page metadata and citations

Migration `0042_eino_pdf_page_indexing.sql` adds `page_number` to `eino_material_chunks`, queue priority/progress fields, and `eino_pdf_index_daily_usage`.

The Mistral OCR adapter preserves each returned page index. Provider page indices are converted from zero-based to one-based PDF page numbers before they are stored or shown to students. If an OCR route only returns flat text and does not provide explicit page boundaries, the index stores a `NULL` page number rather than inventing one. Form-feed page delimiters are treated as explicit page boundaries. In that flat-text case, the page budget counter uses a character-based estimate and the queue dashboard labels the page count as estimated; it is not an exact page count.

Eino chat returns a privacy-safe `sources` list with material title, subject, material identifier, and page number when known. The assistant is instructed not to invent missing page numbers. The student UI displays the source citation below the response. Chunks indexed before migration `0042` retain a `NULL` page number; staff can use the existing material-management “re-index Eino” action to refresh those files gradually within the daily OCR budget.

## Ask Eino about the open PDF page

The PDF viewer sends the currently cached PDF, the current one-based page number, and the student's question to `/api/v1/eino/file-analysis`. Page-scoped OCR sends the corresponding zero-based page selector to Mistral. This path deliberately does not fall back to a provider that cannot guarantee page selection. If the provider does not return the selected page, the request fails rather than analyzing the entire PDF.

The current UI action is available for locally available PDFs no larger than 20 MiB, consistent with the existing Eino file-analysis limit.

## Administration

Staff with the existing academic content authority can enqueue/retry indexing. The queue dashboard is exposed through `GET /api/v1/admin/eino/index-queue` and uses the existing `dashboard.read` permission. Manual enqueue is restricted to `super_admin` and `academic_manager` roles. The dashboard shows status counts, queue depth, daily page/document usage, recent jobs, and retry controls for failed jobs.

## Deployment order

Apply all D1 migrations through `0042_eino_pdf_page_indexing.sql` before routing traffic to the Release 08 Worker code. The repository CI deployment workflow applies remote D1 migrations before deploying the Worker. No production migration is run by the local ZIP preparation process.

## Cost and privacy notes

- OCR work is accounted as soon as the provider returns, even if later chunk persistence fails, so retries do not make the local accounting forget paid work.
- The usage table records date-level totals only; it does not store student identifiers or extracted text.
- Queue errors are clipped before display and indexing telemetry does not include PDF contents.
- The daily page/document limits are controls inside TRINEX. Provider and Cloudflare dashboards remain the source of truth for account-level usage and billing.
