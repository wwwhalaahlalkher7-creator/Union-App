# Development & Maintenance

## قواعد العمل

- استخدم Git branch أو commit واضح لكل تغيير منطقي.
- لا تعدّل production مباشرةً لإصلاح مشكلة يمكن اختبارها في الكود.
- لا تعدّل migrations قديمة.
- لا تضع بيانات اختبار حقيقية في repository.
- لا تعتمد على وثيقة مرحلة قديمة؛ ارجع إلى هذه الوثائق والكود الحالي.

## Flutter

```bash
cd apps/student
flutter pub get
flutter analyze
flutter test
# Regenerate the fixed Android launcher/adaptive/monochrome icon resources.
bash tool/prepare_launcher_icons.sh
```

للبناء:

```bash
flutter build apk --release
flutter build appbundle --release
```

الإصدار يُغيّر من `apps/student/VERSION` فقط، ثم تتم مزامنة `pubspec.yaml` و`lib/core/app_version.dart` عبر:

```bash
cd apps/student
python3 tool/sync_version.py
```

## Launcher icons

- The permanent 1024×1024 source icon is `assets/icons/trinex_icon.png`; it includes both the engineering mark and the TRINEX wordmark.
- `launcher_icons.yaml` generates one fixed Android launcher icon. Its adaptive foreground and Android 13 monochrome layers both include the complete mark and wordmark, sized within the adaptive-icon safe area.
- Automatic seasonal icon switching is intentionally disabled. The Android manifest registers `MainActivity` directly as the single launcher entry; there are no alternate launcher aliases or date-driven icon changes.
- Before an Android build, run `flutter pub get` then `bash tool/prepare_launcher_icons.sh`. After changing artwork, run `python3 ci/student_app_icon_check.py` from the repository root.

## Backend

```bash
cd services/api
npm install --no-audit --no-fund
npm run check
npm run migrate:local
```

للتطوير المحلي:

```bash
cd services/api
npm run dev
```

## D1 migrations

إنشاء migration جديدة:

```text
services/api/migrations/0019_short_description.sql
```

اختبارها محليًا:

```bash
cd services/api
npm run migrate:local
```

التطبيق على الإنتاج يتم من GitHub Actions أو بعد مراجعة صريحة:

```bash
npm run migrate:remote
```

## Contract checks

من جذر المستودع:

```bash
python3 ci/verify_project.py
python3 ci/release_check.py
python3 ci/final_release_check.py
python3 ci/admin_crud_check.py
python3 ci/auth_hardening_check.py
python3 ci/eino_monitor_check.py
python3 ci/eino_observability_check.py
python3 ci/web_security_check.py
python3 ci/xss_dom_check.py
python3 ci/flutter_secure_storage_check.py
```

## عند إصلاح bug

1. حدّد الطبقة المالكة للمشكلة.
2. أضف regression check إذا كان الخطأ قابلًا للتكرار.
3. أصلح المصدر، لا العرض فقط.
4. شغّل الاختبار الأقرب ثم suite المناسب.
5. حدّث الوثيقة التشغيلية فقط إذا تغير behavior أو procedure.
6. اكتب commit يصف السبب والنتيجة.

## ما لا نفعله

- لا نضيف README باسم Stage جديد.
- لا نكرر نفس secret instructions في عدة ملفات.
- لا ننسخ API URL في عشرات الملفات دون سبب.
- لا نحذف migration مطبقة.
- لا نضع أسرار AI أو signing في التطبيق.
