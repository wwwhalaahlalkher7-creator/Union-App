# Configuration & Secrets

## قاعدة ذهبية

**المستودع لا يحتوي أسرار إنتاج.** أي قيمة حساسة يجب أن تكون في GitHub Secrets أو Cloudflare Secrets أو Script Properties الخاصة بـGoogle Apps Script.

## Cloudflare Worker

المتغيرات العامة الحالية في `services/api/wrangler.toml`:

| المتغير | النوع | الغرض |
|---|---|---|
| `APP_VERSION` | Variable | آخر إصدار منشور رسميًا؛ لا يحدّثه CI، ويُزامن من `apps/student/VERSION` في Production App Release بعد التأكد من أن رابط التحميل الحي يقدّم APK المنشور |
| `MINIMUM_APP_VERSION` | Variable | أقل إصدار مدعوم |
| `APP_UPDATE_URL` | Variable | صفحة التحديث الثابتة؛ تبقى فارغة حتى تجهيز صفحة التحميل |
| `APP_RELEASE_NOTES` | Variable | ملاحظات آخر إصدار رسمي؛ تُحدّث مع `APP_VERSION` في Production App Release فقط |
| `API_VERSION` | Variable | عقد API، حاليًا `v1` |
| `EINO_*_DAILY_LIMIT` | Variable | حدود Eino اليومية |
| `GOOGLE_APPS_SCRIPT_DRIVE_URL` | GitHub Secret → Worker Variable | رابط Web App لمشروع TRINEX Drive، يُحقن وقت النشر |
| `GOOGLE_APPS_SCRIPT_GMAIL_URL` | GitHub Secret → Worker Variable | رابط Web App لمشروع TRINEX Gmail، يُحقن وقت النشر |
| `ALLOWED_ORIGINS` | Variable | Origins المسموح بها للمتصفح |

الأسرار:

| Secret | الاستخدام |
|---|---|
| `FREE_AI_BASE_URL` | عنوان Free.ai API الاحتياطي |
| `FREE_AI_API_KEY` | مفتاح Free.ai الاحتياطي |
| `MISTRAL_API_KEY` | مفتاح Mistral |
| `GROQ_API_KEY` | مفتاح Groq |
| `EINO_MISTRAL_TEXT_MODEL` | نموذج النص الأساسي: `mistral-small-2603` |
| `EINO_GROQ_TEXT_MODEL` | نموذج النص الاحتياطي: `openai/gpt-oss-120b` |
| `EINO_MISTRAL_VISION_MODEL` | نموذج الرؤية: `mistral-small-2603` |
| `EINO_GROQ_VISION_MODEL` | نموذج الرؤية الاحتياطي: `qwen/qwen3.8-27b` |
| `EINO_MISTRAL_OCR_MODEL` | OCR الأساسي: `mistral-ocr-latest` |
| `EINO_GROQ_STT_MODEL` | STT الأساسي: `whisper-large-v3-turbo` |
| `EINO_GROQ_TTS_MODEL` | TTS العربي الأساسي: `canopylabs/orpheus-arabic-saudi` |
| `EINO_EMBEDDING_BASE_URL` | مزود embeddings الاختياري بصيغة OpenAI-compatible |
| `EINO_EMBEDDING_MODEL` | نموذج embeddings الاختياري |
| `GOOGLE_APPS_SCRIPT_DRIVE_TOKEN` | مصادقة Worker مع مشروع TRINEX Drive |
| `GOOGLE_APPS_SCRIPT_GMAIL_TOKEN` | مصادقة Worker مع مشروع TRINEX Gmail |
| `STAFF_BOOTSTRAP_TOKEN` | تهيئة أول مدير عند الحاجة |

لا تضع هذه القيم في Dart أو JavaScript الخاص بالواجهة.

## Google Apps Script

المجلد `services/api/App Script/` يحتوي كودين مستقلين لاثنين من Web Apps:

### TRINEX Drive
Script Properties:
- `ROOT_FOLDER_ID`
- `API_TOKEN`
- `STATS_SHEET_ID` (اختياري)

Worker:
- `GOOGLE_APPS_SCRIPT_DRIVE_URL`
- `GOOGLE_APPS_SCRIPT_DRIVE_TOKEN`

### TRINEX Gmail
Script Properties:
- `EMAIL_API_TOKEN`

Worker:
- `GOOGLE_APPS_SCRIPT_GMAIL_URL`
- `GOOGLE_APPS_SCRIPT_GMAIL_TOKEN`

يجب نشر كل مشروع كـ Web app مستقل. كلاهما يعمل `Execute as: Me` و`Who has access: Anyone`.


## GitHub Actions

الأسرار المستخدمة حاليًا تشمل، بحسب workflow:

- Apps Script adapters: `GOOGLE_APPS_SCRIPT_DRIVE_URL`, `GOOGLE_APPS_SCRIPT_DRIVE_TOKEN`, `GOOGLE_APPS_SCRIPT_GMAIL_URL`, `GOOGLE_APPS_SCRIPT_GMAIL_TOKEN`.
- الـURLs الأربعة الخاصة بـApps Script تُقرأ من GitHub Secrets فقط؛ لا تُحفظ في `services/api/wrangler.toml`. أثناء النشر يستخدم الـworkflow `wrangler --var` للـURLs و`wrangler secret put` للـtokens.

- Cloudflare: `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID`.
- Eino providers: `MISTRAL_API_KEY`, `GROQ_API_KEY`, و`FREE_AI_API_KEY` عند تفعيل fallback الأخير.
- Eino embeddings: `EINO_EMBEDDING_BASE_URL`, `EINO_EMBEDDING_API_KEY`, `EINO_EMBEDDING_MODEL` عند تفعيل الذاكرة الدلالية.
- Android signing: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`, `ANDROID_STORE_PASSWORD`.
- InfinityFree: `INFINITYFREE_FTP_USERNAME`, `INFINITYFREE_FTP_PASSWORD`.

- InfinityFree remote deployment path: `/ush-eng.great-site.net/htdocs/`.

## قبل تغيير secret

1. تأكد من اسم المتغير في `services/api/wrangler.toml` وworkflow.
2. لا ترسل القيمة في issue أو chat أو commit.
3. إذا تغير اسم secret، حدّث كل المستهلكين في نفس التغيير.
4. بعد التغيير شغّل workflow أو فحص health المناسب.


## Optional Cloudflare Worker monitoring

The admin **System Monitoring** page can display operational metrics from Cloudflare Workers Analytics (requests, errors, subrequests, and CPU-time percentiles). This integration is optional and returns a clear not-configured state until a dedicated read-only token is added.

- Add GitHub Actions secret `CF_ANALYTICS_API_TOKEN` with only **Account Analytics Read** permission. Do not reuse the deployment token.
- The deployment workflow provides the Cloudflare account ID as runtime secret `CF_ANALYTICS_ACCOUNT_ID`.
- The Worker script defaults to `leo-association-api`; set `CF_ANALYTICS_SCRIPT_NAME` only if its deployed script name changes.

These are operational analytics metrics, may be sampled/aggregated by Cloudflare, and are not a billing statement or an exact billable-usage calculation.
