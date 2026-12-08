# Improvement Release 03 — Website & PWA

## Scope

This release completes the website-focused improvement group:

- Confirm the active production publishing route.
- Remove external Google Fonts and Font Awesome CDN dependencies.
- Reduce static page weight and improve local asset loading.
- Add installable PWA metadata and a public-only offline shell.

## Implemented

1. Confirmed that the active production workflow builds `dist/` and deploys it to InfinityFree via FTPS. `web/portal/wrangler.toml` and `worker/index.js` remain an optional, currently unpublished Cloudflare Worker alternative; this release does not change hosting, DNS, or deployment credentials.
2. Replaced external font downloads with the native system font stack.
3. Replaced remote Font Awesome font/CSS requests with a local SVG sprite and a compatibility adapter for existing and dynamically inserted icon markup. Icon attribution is recorded in `web/portal/THIRD_PARTY_NOTICES.txt`.
4. Reduced the favicon to 96×96, the Apple touch icon to 180×180, and the download-page app mark to a compact WebP. Open Graph images now use the 512px TRINEX icon.
5. Added `site.webmanifest`, PWA icons, `pwa.js`, `sw.js`, `offline.html`, and `.htaccess` MIME/cache rules.
6. The service worker caches only same-origin public pages and static assets. It does not cache cross-origin API calls, `/api/` paths, `/admin` routes, POST requests, authentication, or student data. The precached shell is kept below 1 MiB.
7. Added `ci/portal_pwa_check.py` and included it in the existing Website CI job.
8. Updated deployment and architecture documentation to state the current InfinityFree route clearly.

## Verification

Passed:

- `npm run build`
- `python3 ci/portal_pwa_check.py` (32 assertions)
- `python3 ci/web_security_check.py`
- `python3 ci/xss_dom_check.py`
- `python3 ci/verify_project.py`
- `python3 ci/workflow_consistency_check.py`
- `python3 ci/version_consistency_check.py`
- `python3 ci/admin_version_check.py`
- `python3 ci/backend_api_contract_check.py`
- `python3 ci/admin_app_contract_check.py`
- `python3 ci/color_theme_check.py`
- `python3 ci/offline_cache_check.py`
- `python3 ci/release_check.py`
- `python3 ci/final_release_check.py`
- Node syntax checks for public portal JavaScript and Worker files.
- HTML structure, embedded JavaScript, and CSS syntax checks.

A full interactive browser/PWA install test was not possible in the build environment because its managed Chromium policy blocks local HTTP navigation. Verify installation and offline navigation on the production HTTPS domain after deployment.

## Deployment notes

- No production deployment was performed.
- The website CI will continue deploying to the existing InfinityFree target on `main` when the workflow conditions are met.
- After deployment, verify `/site.webmanifest`, `/sw.js`, the install prompt, and offline navigation from a previously visited public page.
- Keep the service worker cache version updated when changing its precache list or caching policy.
- Application versions and database migrations were not changed.
