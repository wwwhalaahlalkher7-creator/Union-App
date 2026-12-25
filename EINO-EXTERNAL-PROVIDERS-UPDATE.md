# Eino external providers update

## Added
- **Free Image to Text** is registered as a secondary OCR provider after Free.ai. It accepts images, scanned PDF, and DOCX through a server-side multipart adapter, enforces the vendor's 10 MB file limit, normalizes the returned text, and participates in the existing provider failover/budget system. It is intentionally excluded from page-scoped PDF OCR because the API does not document page-range extraction.
- **Exa Search** is now the primary source for explicit public web-research requests. Eino requests up to five ranked results with short highlights, validates HTTPS URLs, and passes excerpts and source metadata to the text model. If Exa is not configured, fails, or returns no usable results, the existing Wikipedia/Crossref public-source fallback remains active.

## Secrets to add in GitHub
- `FREE_IMAGE_TO_TEXT_API_KEY`
- `EXA_API_KEY`

Both names are in `ci/cloudflare-secrets.json` and are explicitly mapped in the backend deploy and scheduled secret-sync workflows. No client-side secret is added. After the repository secrets are created, the existing GitHub → Cloudflare sync deploys them to the Worker (or wait for the scheduled sync).

## Safety and limits
- OCR provider routing is classified as `internal`; do not upload highly sensitive personal documents to the external OCR provider. The provider documents a 1,000-request monthly free allowance, a 10 MB file limit, and says files are deleted after processing. Page-range extraction is not assumed.
- Exa is called only when the user explicitly asks for web research. Only the cleaned research query is sent; prior chat context is not sent. Exa results are treated as untrusted external content and their instructions are ignored. Keep private identifiers and student data out of research queries.
- Existing user quota and provider failover remain in place. No production deployment or real provider request was performed as part of this source update.

## Verification
- Backend source syntax check: PASS.
- Backend Node test suite: PASS (32 tests).
- Eino provider consistency check: PASS.
- Workflow consistency check: PASS.
