# Troubleshooting

## 1. API يرجع 503

ابدأ بـ:

```text
GET /api/v1/health?deep=true
```

فرّق بين:

- D1 غير متصل → راجع binding/database/migrations.
- Eino غير متاح → راجع مزود المهمة المحددة في `services/api/wrangler.toml` وأسرار المزود المناسبة (Cloudflare Workers AI/Groq/Free.ai/OpenRouter) وسجلات Worker.
- Drive غير مهيأ → راجع `GOOGLE_APPS_SCRIPT_DRIVE_URL` و`GOOGLE_APPS_SCRIPT_DRIVE_TOKEN`.
- Gmail غير مهيأ → راجع `GOOGLE_APPS_SCRIPT_GMAIL_URL` و`GOOGLE_APPS_SCRIPT_GMAIL_TOKEN`.

لا تغيّر Flutter قبل تحديد الطبقة الفاشلة.

## 2. Eino يرجع 502/503

افحص أولًا:

1. `FREE_AI_BASE_URL` مضبوط على `https://api.free.ai/v1` (ولا تضف `/chat/completions` في المتغير).
2. يمكن أن يحتوي العنوان على `/v1`، والكود يتعامل مع ذلك.
3. `FREE_AI_API_KEY` صحيح داخل GitHub/Cloudflare Secrets.

## 3. Flutter لا يمر CI

شغّل محليًا:

```bash
cd apps/student
flutter pub get
flutter analyze
flutter test
```

إذا كان الفشل في version metadata، افحص `apps/student/VERSION` ثم شغّل `tool/sync_version.py`.

## 4. D1 migration تفشل

لا تعدّل migration قديمة. افحص:

```bash
cd services/api
npm run migrate:local
```

ثم راجع آخر migration فقط، وعلاقات foreign keys وترتيب الملفات الرقمي.

## 5. تطبيق الإدارة لا يسجل الدخول

تحقق من:

- `POST /api/v1/auth/staff/login`.
- صحة `user_id` وكلمة المرور.
- صلاحية session وتخزينها الآمن.
- أن عنوان API الافتراضي في `apps/admin/lib/src/api_service.dart` صحيح.
- أن Worker والـBackend يعيدان الاستجابة المتوقعة للمسار.

## 6. الموقع لا يعرض المحتوى

تحقق من:

- API health.
- endpoint public المطلوب.
- CORS للمتصفح.
- حالة D1.
- عدم وجود dependency قديمة على Apps Script/Airtable.

## قاعدة التشخيص

ابدأ من الأسفل إلى الأعلى:

```text
Provider / Drive → Worker → API contract → Dashboard/Flutter → UI
```

لا تعالج UI symptom إذا كانت البيانات لا تصل أصلًا.
