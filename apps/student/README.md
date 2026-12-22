# TRINEX Flutter App

تطبيق Android مبني بـ Flutter. الواجهة تعتمد على TRINEX API ولا تحتوي مفاتيح مزودي AI أو قواعد بيانات مباشرة.

## Quick start

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

## Release build

```bash
flutter build apk --release
flutter build appbundle --release
```

## Version

المصدر الوحيد:

`VERSION`

بعد تعديل الإصدار:

```bash
python3 tool/sync_version.py
```

## Structure

- `lib/app/` — app shell + routing.
- `lib/core/` — network/storage/theme/update/config.
- `lib/data/` — models + repositories.
- `lib/features/` — screens/features.
- `lib/shared/widgets/` — reusable UI.
- `test/` — focused automated tests.

للمعمارية وسياسة الإصدار راجع `../../docs/ARCHITECTURE.md` و`../../docs/RELEASE.md`.

## Android home-screen widget and motion policy

- The Android **TRINEX Schedule** widget shows the next lecture, time range, and room/lecturer when space permits. Add it from the Android launcher widget picker (long-press the home screen → Widgets → TRINEX Schedule).
- The widget syncs from the timetable when the student opens Home or Schedule. It stores only a localized timetable snapshot on-device, clears that snapshot on logout, and recalculates the next lecture locally. Its 30-minute Android widget refresh does not call the backend or keep a background service alive.
- The widget is resizable: compact sizes prioritize the subject and time; larger sizes also show the room/lecturer and an Open Schedule hint.
- Dashboard entrance animations are short, one-shot opacity/translation effects. They are disabled when the OS requests reduced motion. Eino's custom-painted motion is isolated with repaint boundaries and retains its existing pause/low-activity behavior.
- No animation/video dependency or backend service was added for these changes.
