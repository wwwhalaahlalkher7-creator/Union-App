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
   ├── Publish and verify GitHub Release assets
   └── Update only Worker APP_VERSION (no migrations, secret changes, or other backend settings)
          └── Verify the new version and unchanged public update metadata
```

## Backend

Workflow: `.github/workflows/ci.yml` (jobs: `backend`, `backend_deploy`)

يعمل عند تغيّر ملفات الـBackend ذات الصلة. على Pull Request يكتفي بالتحقق وdry-run، وعلى `main` ينفذ نشر Worker وتطبيق D1 migrations ومزامنة الأسرار المطلوبة. أزيلت المزامنة المجدولة المنفصلة؛ مزامنة الأسرار أصبحت جزءًا من `ci/deploy_backend.sh` فقط.

**مهم:** نشر Backend من `CI` لا يرفع رقم إصدار التطبيق. يستخرج الـworkflow رقم التطبيق من أحدث GitHub Release منشور، ويتأكد أن ملف `TRINEX.apk` موجود وقابل للتنزيل، ثم يمرر هذه القيمة صراحةً إلى Wrangler عبر `APP_VERSION`. لذلك فإن تغييرات Backend أو النسخ التجريبية لا تجعل التطبيق يعلن عن إصدار لم يُنشر بعد.

إذا لم يوجد GitHub Release منشور يحتوي APK رسميًا، يفشل مسار النشر الوقائي بدلاً من تخمين رقم إصدار أو نشر رقم مرشح.

لمزامنة سر تغيّر في إعدادات GitHub دون تعديل ملفات Backend، شغّل `ci.yml` يدويًا واختر `deploy_backend = true`. يبقى التشغيل اليدوي العادي دون نشر ما لم يتم تفعيل هذا الخيار.

## Flutter

Workflow: `.github/workflows/ci.yml` (job: `flutter`)

يعمل عند تغيّر ملفات Flutter ذات الصلة، ويشغّل analyze/test ويبني APK وAAB موقّعين كـArtifacts للاختبار على `main`. هذه الملفات تجريبية وليست Release منشورًا، ولا تغيّر رقم الإصدار الذي يعلنه Backend.

## Production App Release

Workflow: `.github/workflows/release.yml`

يعمل يدويًا بعد تأكيد الإصدار. يقرأ `apps/student/VERSION`، يتحقق من version/build، ثم يبني APK الإنتاج ويوقّعه وينشر الملفات التالية في GitHub Releases:

- `TRINEX.apk`
- `TRINEX.zip`
- `SHA256SUMS.txt`

بعد النشر يتحقق من أن GitHub Release منشور وغير Draft أو Prerelease، وأن الأصول الثلاثة موجودة. لا توجد أي خطوة لفحص صفحة الموقع أو تنزيل APK منها؛ نشر التطبيق لا يعتمد على استجابة استضافة الموقع.

بعد نجاح تحقق GitHub Release فقط، يشغّل `ci/sync_release_metadata.py` الذي يعدّل `APP_VERSION` وحده في إعداد Wrangler، ثم ينشئ Worker version جديدًا باستخدام `wrangler versions upload --keep-vars --var APP_VERSION:<version>` ويفعّله. لا يشغّل هذا المسار D1 migrations ولا يعيد رفع الأسرار ولا يغيّر `APP_UPDATE_URL` أو `APP_RELEASE_NOTES` أو كود Backend.

قبل التحديث وبعده، يقارن الـworkflow بيانات `/api/v1/version` و`/api/v1/app/update` ويتأكد أن الحقل الوحيد الذي تغيّر هو رقم الإصدار. كما يتحقق من صحة `/api/v1/health`.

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
