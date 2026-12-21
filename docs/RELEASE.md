# Release Process

## المصدر الوحيد للإصدار

الملف الوحيد الذي نعدله يدويًا للإصدار هو:

`apps/student/VERSION`

الصيغة:

```text
MAJOR.MINOR.PATCH+BUILD
# Release notes written here become the release notes automatically.
```

مثال:

```text
2.1.0+5
# إصلاحات وتحسينات في التحقق من التحديثات.
```

من هذا الملف يتم توليد تلقائيًا:

- Flutter/Android version name = `MAJOR.MINOR.PATCH`.
- Android build number = قيمة `BUILD` بعد علامة `+`.
- GitHub tag = `vMAJOR.MINOR.PATCH`.
- GitHub Release وملاحظات الإصدار.
- Backend `APP_VERSION` فقط، في Production App Release بعد نجاح نشر GitHub Release. بقية إعدادات Backend لا تتغير ضمن خطوة تحديث الإصدار.

## النسخ التجريبية وCI

نسخ CI التجريبية وArtifacts ليست إصدارات رسمية ولا تغيّر رقم الإصدار الذي يعلنه Backend.

عند نشر تغييرات Backend من workflow `CI`:

1. يجري التحقق والاختبارات وتطبيق D1 migrations عند الحاجة.
2. يُقرأ رقم آخر GitHub Release منشور.
3. يُشترط وجود `TRINEX.apk` وقابلية تنزيله.
4. ينشر Worker مع إبقاء `APP_VERSION` مساويًا لآخر إصدار منشور.

لا يشغّل `CI` سكربت `ci/sync_release_metadata.py` ولا يرفع رقم الإصدار إلى قيمة مرشحة موجودة في `apps/student/VERSION` أو `wrangler.toml`.

## Production App Release

شغّل `.github/workflows/release.yml` يدويًا بعد التأكد من أن `apps/student/VERSION` جاهز، ثم فعّل تأكيد `confirm_release`.

ينفّذ الـworkflow بالتسلسل:

1. يتحقق من version/build ومن عدم تخفيض رقم البناء.
2. يشغّل فحوصات المشروع.
3. يبني APK موقّعًا بمفتاح الإنتاج ويتحقق من التوقيع.
4. ينشئ/يحدّث GitHub Release ويرفع `TRINEX.apk` و`TRINEX.zip` و`SHA256SUMS.txt`.
5. يتحقق من أن الـRelease منشور وغير Draft أو Prerelease وأن الأصول الثلاثة موجودة.
6. لا يجري أي تحقق من الموقع أو صفحة التحميل.
7. بعد نجاح GitHub Release فقط، يحدّث `ci/sync_release_metadata.py` قيمة `APP_VERSION` وحدها في إعداد Wrangler.
8. يرفع Worker version عبر `wrangler versions upload --keep-vars --var APP_VERSION:<version>` ثم يفعّله، دون تشغيل migrations أو تحديث الأسرار أو أي عمليات Backend أخرى.
9. يتحقق من صحة API ومن أن `appVersion` و`latestVersion` أصبحا رقم الإصدار الجديد، مع تطابق بقية بيانات `/api/v1/version` و`/api/v1/app/update` مع قيمها السابقة.

إذا فشل نشر GitHub Release أو لم تتوفر الأصول الثلاثة، يتوقف الـworkflow قبل تحديث `APP_VERSION` في Backend.

## سياسة التحديث داخل التطبيق

المقارنة بين الإصدارات تعتمد على `MAJOR.MINOR.PATCH` فقط، ولا تستخدم رقم البناء `+BUILD` لاكتشاف إصدار جديد. لذلك يجب ألا يتقدم `APP_VERSION` في Backend قبل اكتمال نشر APK الرسمي.

## Release checklist

- [ ] تعديل `apps/student/VERSION` فقط.
- [ ] كتابة ملاحظات الإصدار بعد `#` عند الحاجة.
- [ ] CI على `main` ناجح.
- [ ] production signing secrets متاحة.
- [ ] GitHub Release يحتوي `TRINEX.apk` و`TRINEX.zip` و`SHA256SUMS.txt`.
- [ ] API health سليم.
- [ ] `appVersion` في API يطابق الـRelease المنشور.
- [ ] لا توجد secrets أو ملفات build حساسة في Git.

## GitHub Release

الـRelease الرسمي يحتوي على:

- `TRINEX.apk` — ملف APK الرسمي الذي يستخدمه رابط التنزيل الثابت.
- `TRINEX.zip` — نسخة مضغوطة من نفس `TRINEX.apk`.
- `SHA256SUMS.txt` — بصمات SHA-256 للملفين.

GitHub يوفر source archives تلقائيًا للـtag، لذلك لا نضيف source zip إضافيًا.
