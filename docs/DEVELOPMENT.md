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
# Regenerate the primary Android launcher/adaptive/monochrome icon resources.
dart run launcher_icons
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

- The 1024×1024 default PNG is `assets/icons/trinex_icon.png`.
- `launcher_icons.yaml` configures legacy, adaptive, and Android 13 monochrome output; its transparent source art lives under `tool/icon_sources/` so it is not bundled as Flutter runtime assets.
- Only the default 1024px icon and four seasonal 1024px master images are kept as artwork. The two reusable transparent adaptive layers (foreground and monochrome) are shared by all occasions; seasonal foreground duplicates are deliberately not stored.
- `launcher_icons.yaml` is actively consumed by `dart run launcher_icons` to generate the default legacy, adaptive, and Android 13 monochrome resources. `tool/generate_seasonal_launcher_icons.dart` creates the density PNGs required by Dynamic App Icon Plus. All generated density PNGs are git-ignored and are included in the APK only after build preparation.
- Seasonal occasions: Sudan Independence Day (19 December), Ramadan, Eid al-Fitr, and Eid al-Adha. Dynamic App Icon Plus requires Android API 24, so the student app minimum is clamped to API 24 (Android 7.0). The resolver is offline and checks dates on startup/resume; it does not schedule background work.
- Seasonal changes are queued with `deferUntilBackground: true` and flushed on `AppLifecycleState.paused`. Do not move the launcher filter back onto `MainActivity`; preserve the `.default` alias and the debug-only launcher overlay.
- Before any Android build (including local debug builds), run `flutter pub get` then `bash tool/prepare_launcher_icons.sh`. CI runs this automatically. After changing artwork, run `python3 ../../ci/seasonal_app_icons_check.py` from the repository root.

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
