# Deployment Runbook

## المسار الطبيعي

```text
push main / Pull Request
   ├── Flutter-related changes → Flutter CI → analyze/test/build signed test artifacts
   ├── Backend-related changes → Backend CI → validate → deploy Worker + D1
   │      └── APP_VERSION remains pinned to the latest published GitHub Release
   └── Website-related changes → Website CI → build/security → deploy to InfinityFree

manual Production App Release
   ├── Build and sign the approved APK
   ├── Publish GitHub Release assets
   ├── Verify the live download page and stable APK URL serve that exact APK
   └── Only then synchronize release metadata and deploy Worker + D1
          └── Verify API /version reports the newly published app version
```

## Backend

Workflow: `.github/workflows/ci.yml` (jobs: `backend`, `backend_deploy`)

يعمل عند تغيّر ملفات الـBackend ذات الصلة. على Pull Request يكتفي بالتحقق وdry-run، وعلى `main` ينفذ نشر Worker وتطبيق D1 migrations ومزامنة الأسرار المطلوبة.

**مهم:** نشر Backend من `CI` لا يرفع رقم إصدار التطبيق. يستخرج الـworkflow رقم التطبيق من أحدث GitHub Release منشور، ويتأكد أن ملف `TRINEX.apk` موجود وقابل للتنزيل، ثم يمرر هذه القيمة صراحةً إلى Wrangler عبر `APP_VERSION`. لذلك فإن تغييرات Backend أو النسخ التجريبية لا تجعل التطبيق يعلن عن إصدار لم يُنشر بعد.

إذا لم يوجد GitHub Release منشور يحتوي APK رسميًا، يفشل مسار النشر الوقائي بدلاً من تخمين رقم إصدار أو نشر رقم مرشح.

## Flutter

Workflow: `.github/workflows/ci.yml` (job: `flutter`)

يعمل عند تغيّر ملفات Flutter ذات الصلة، ويشغّل analyze/test ويبني APK وAAB موقّعين كـArtifacts للاختبار على `main`. هذه الملفات تجريبية وليست Release منشورًا، ولا تغيّر رقم الإصدار الذي يعلنه Backend.

## Production App Release

Workflow: `.github/workflows/release.yml`

يعمل يدويًا بعد تأكيد الإصدار. يقرأ `apps/student/VERSION`، يتحقق من version/build، ثم يبني APK الإنتاج ويوقّعه وينشر الملفات التالية في GitHub Releases:

- `TRINEX.apk`
- `TRINEX.zip`
- `SHA256SUMS.txt`

بعد النشر لا يحدّث Backend مباشرة. يتحقق أولاً من أن الـRelease منشور وغير Draft، وأن ملف APK موجود، وأن صفحة التحميل الحية تعرض رابط التنزيل الرسمي الثابت، ثم ينزّل الملف من رابط `releases/latest` ويقارن بايتاته مع APK الذي بُني في الـworkflow.

**فقط بعد نجاح هذا التحقق** يشغّل `ci/sync_release_metadata.py` لتحديث `APP_VERSION` وملاحظات الإصدار في إعداد Wrangler، ثم ينشر Backend ويطبّق migrations ويزامن الأسرار. وفي النهاية يتحقق من `/api/v1/health` و`/api/v1/version` وأن `appVersion` يساوي إصدار التطبيق المنشور.

رابط التنزيل الثابت الذي تستخدمه صفحة الموقع:

```text
https://github.com/wwwhalaahlalkher7-creator/Union-App/releases/latest/download/TRINEX.apk
```

الموقع لا يستضيف نسخة APK منفصلة؛ صفحة التحميل الحية توجه إلى GitHub Release الرسمي. لذلك يُعد نجاح تنزيل هذا الرابط ومطابقته للملف المنشور هو بوابة التأكد من توفر التطبيق للطلاب.

## Website

Workflow: `.github/workflows/ci.yml` (job: `website`)

يتحقق من JavaScript وموارد PWA وسياسة المصادر، ثم ينشر `dist/` إلى InfinityFree عبر FTPS عند تغيّر ملفات الموقع على `main`. هذا هو مسار نشر ملفات الموقع الثابتة؛ `web/portal/wrangler.toml` و`worker/index.js` بديل Cloudflare غير منشور حاليًا.

صفحة التحميل لا تعتمد على `release.json` مستضاف على InfinityFree؛ زر التنزيل مرتبط مباشرةً بأحدث GitHub Release Asset.

## تحقق بعد النشر

### API

```text
GET /api/v1/health
GET /api/v1/version
GET /api/v1/app/update
```

تحقق من:

- `status` واتصال D1 في health.
- `apiVersion`.
- `appVersion` و`minimumAppVersion`.
- تطابق `appVersion` مع آخر GitHub Release بعد Production App Release فقط.

### Website

تحقق من:

- الصفحة الرئيسية.
- `/admin/`.
- تسجيل دخول الإدارة.
- تحميل المحتوى من API.
- زر تنزيل التطبيق وأنه يشير إلى GitHub Releases.

### Eino

اختبر طلبًا عاديًا من التطبيق، ثم راقب `admin/security/eino-usage` إذا كان لديك صلاحية الإدارة.

## Rollback

لا تعكس migration بإعادة تسمية أو حذف الملف. عند وجود migration خاطئة، أنشئ migration تصحيحية.

للتطبيق/الموقع، استخدم Git commit معروفًا ثم أعد النشر بعد التأكد من توافق D1/API.

## Signing

لا يتم تضمين keystore في المستودع. تحديث Android فوق نسخة منشورة يتطلب نفس مفتاح توقيع الإنتاج و`versionCode` أعلى.
