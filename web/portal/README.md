# TRINEX Website

الموقع العام فقط. الإدارة تتم حصريًا من تطبيق Flutter المستقل `TRINEX-Admin` عبر TRINEX API.

## Production publishing
- المسار الإنتاجي المعتمد: GitHub Actions → بناء `dist/` → FTPS إلى InfinityFree.
- العنوان العام: `https://ush-eng.great-site.net/`.
- `wrangler.toml` و`worker/index.js` يحتفظ بهما كمكوّن بديل لاستضافة Cloudflare Workers Static Assets؛ لا ينشرهما Workflow الحالي ولا يعتمد عليهما المسار الإنتاجي الحالي.
- لا تغيّر مسار النشر إلى Cloudflare دون قرار منفصل وتحديث DNS/Routes وأسرار النشر واختبارات الإنتاج.

## PWA and offline behavior
- `site.webmanifest` يعرّف بيانات التثبيت وأيقونات TRINEX.
- `sw.js` يخزن صفحات الموقع العامة والموارد الثابتة فقط.
- عند انقطاع الشبكة، تُفتح الصفحة العامة المخزنة سابقاً أو صفحة `offline.html`.
- لا يخزّن Service Worker طلبات API أو أي محتوى مصادق عليه أو مسارات الإدارة.
- بيانات الأخبار والمواد والفعاليات التي تأتي من API تحتاج اتصالاً حديثاً؛ لا يدّعي وضع PWA أنها متاحة دون اتصال.

## Structure
```text
web/portal/
├── public pages + local assets
├── icons.svg / icons.js / icons.css
├── site.webmanifest / sw.js / offline.html
└── worker/                 optional, currently unpublished Worker alternative
```

`npm run build` ينشئ `dist/` من ملفات الموقع العامة فقط. مسار `/admin` غير منشور؛ الإدارة تتم من تطبيق TRINEX-Admin الأصلي.

## Data flow
```text
Public Website ─┐
TRINEX-Admin ────┴──> TRINEX API ──> D1 / R2 / Drive adapter
```
