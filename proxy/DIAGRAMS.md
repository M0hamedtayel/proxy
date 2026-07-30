# وصف المشروع الكامل — لاستخدامه في إنشاء صور الدياجرام

## نبذة عن المشروع (سطرين)

خدمة اشتراكات API لموديل **Qwen 3.6**: بروكسي مركزي (LiteLLM) شغّال على VPS
واحد (`54.152.241.251:4000`)، قدّامه المشتركين بمفاتيح `sk-...` خاصة، ووراه
**12 سيرفر استدلال (inference)** موزّعين، كل واحد شغّال llama.cpp / vLLM
بنسخة من Qwen 3.6. البروكسي بيوزّع الحِمل، بيفرض rate limits، بيتتبّع
الاستهلاك في Postgres، وبيدعم streaming. المشتركين بيتعاملوا معاه كأنه
OpenAI API عادي.

---

## دياجرام 1: المعمارية العامة (System Architecture)

**النوع المقترح:** مخطط طبقات أفقي من الشمال لليمين (أو فوق لتحت).

**3 طبقات:**

### الطبقة 1 — العملاء (Clients)
- مجموعة مشتركين (أشخاص/تطبيقات)، كل واحد معاه:
  - **API Key** خاص بيه (`sk-...`)
  - بيستخدم أي أداة متوافقة OpenAI: Python SDK، curl، Cherry Studio، ChatBox، Open WebUI
- كلهم بيبعتوا على عنوان واحد: `http://54.152.241.251:4000/v1`
- الموديل المطلوب دايمًا: `qwen-3.6`

### الطبقة 2 — الـ VPS (قلب النظام) — صندوق كبير في النص
جوّاه صندوقين (Docker containers):

**أ. LiteLLM Proxy** (البورت 4000) — بيعمل بالترتيب:
1. **Authentication** — يتحقق من الـ API key
2. **Rate Limiting** — يتأكد إن المشترك ما عدّاش حدّه (طلبات/دقيقة)
3. **Load Balancer** — يختار السيرفر الأقل انشغالًا (least-busy) من الـ12
4. **Retry & Failover** — لو السيرفر فشل يحاول 3 مرات على سيرفرات تانية
5. **Usage Tracking** — يسجّل الطلب والتوكِنز في قاعدة البيانات
6. **Streaming passthrough** — يمرّر الرد المتدفق (SSE) للعميل

**ب. PostgreSQL** — بيخزّن:
- المفاتيح (Virtual Keys) وحالتها (active/blocked/expired)
- سجلّ الاستهلاك (Spend Logs): طلبات + توكِنز لكل مفتاح
- إعدادات الحدود لكل مشترك

**ج. Admin Dashboard** (`/ui`) — واجهة الإدارة (جزء من LiteLLM):
- إنشاء/إيقاف/حذف مفاتيح، متابعة الاستهلاك

### الطبقة 3 — سيرفرات الاستدلال (Backend Pool)
- **12 سيرفر** مستقلين، كل واحد IP وبورت مختلف
- كل سيرفر شغّال نسخة من Qwen 3.6 (أحجام 27B و 35B بتكميمات مختلفة)
- أمثلة: `163.7.144.55:8090`، `8.209.245.37:1234`، `220.123.138.123:8000` ... إلخ
- كلهم بيعرضوا OpenAI-compatible endpoint (`/v1/chat/completions`)
- ارسمهم كشبكة/مجموعة صناديق متطابقة، وواحد منهم عليه علامة ✗ حمراء
  (down) والأسهم بتتجنّبه — توضيح للـ failover

**الأسهم:** العملاء → البروكسي (سهم واحد سميك) → 12 سهم رفيع للسيرفرات.
سهم ثنائي بين LiteLLM و Postgres.

---

## دياجرام 2: رحلة الطلب (Request Flow / Sequence Diagram)

**النوع المقترح:** Sequence diagram بـ 4 أعمدة:
`المشترك` → `LiteLLM Proxy` → `PostgreSQL` → `سيرفر Qwen`

**الخطوات بالترتيب:**
1. المشترك يبعت `POST /v1/chat/completions` ومعاه `Authorization: Bearer sk-xxx` و `model: qwen-3.6` و `stream: true`
2. البروكسي يسأل Postgres: المفتاح ده صالح؟ (موجود؟ مش blocked؟ مش منتهي؟)
3. Postgres يرد: ✓ صالح، والحد بتاعه 20 طلب/دقيقة
4. البروكسي يتحقق من الـ rate limit — لو عدّى الحد يرجّع `429 Too Many Requests` (فرع بديل)
5. الـ Router يختار سيرفر من الـ12 (استراتيجية least-busy)
6. يبعت الطلب للسيرفر المختار
   - **فرع الفشل:** لو السيرفر مش بيرد → cooldown 30 ثانية للسيرفر ده → retry على سيرفر تاني (حتى 3 محاولات)
7. السيرفر يبدأ يرد **streaming** (SSE chunks) — البروكسي يمرّرها للمشترك أول بأول
8. بعد اكتمال الرد: البروكسي يكتب في Postgres سجلّ الاستهلاك (المفتاح، عدد التوكِنز input/output، الوقت)
9. المشترك استلم الرد كامل

---

## دياجرام 3: دورة حياة الاشتراك (Subscription Lifecycle)

**النوع المقترح:** Flowchart دائري أو خطي بأيقونات.

1. **التواصل** — العميل يشوف صفحة الهبوط (GitHub Pages) → يضغط "اشترك" → يتواصل (تيليجرام/واتساب)
2. **الدفع** — يختار باقة: Starter $5 (10 rpm) / Pro $15 (30 rpm) / Business $40 (60+ rpm)
3. **إصدار المفتاح** — الأدمن يشغّل على الـVPS:
   `./newkey.sh "ahmed" 20 30` → LiteLLM يولّد مفتاح `sk-...` بحد 20 طلب/دقيقة وصلاحية 30 يوم → يتخزن في Postgres
4. **التسليم** — الأدمن يبعت للعميل 3 حاجات: Base URL + API Key + اسم الموديل `qwen-3.6`
5. **الاستخدام** — العميل يستخدم الخدمة، والاستهلاك بيتسجّل تلقائيًا
6. **المتابعة** — الأدمن يراقب من الـDashboard (`/ui`) أو `/key/info`
7. **التجديد أو الإيقاف** —
   - جدّد الدفع → مفتاح جديد أو مدّ الصلاحية
   - ما دفعش → `/key/block` (إيقاف) أو `/key/delete` (حذف)
   → يرجع لخطوة 5 أو ينتهي

---

## دياجرام 4: التعافي من الأعطال (Failover & Health)

**النوع المقترح:** رسمة توضيحية بحالتين جنب بعض (قبل/بعد).

**الحالة الطبيعية:** البروكسي بيوزّع على 12 سيرفر أخضر — استراتيجية least-busy
(السيرفر اللي عليه أقل طلبات نشطة ياخد الطلب الجديد).

**حالة العطل:**
- السيرفر رقم 7 وقع (أحمر ✗)
- الطلب اللي كان رايح له فشل → البروكسي يحطه في **cooldown 30 ثانية**
- الطلب يتعاد تلقائيًا على سيرفر تاني (retry، حتى 3 مرات)
- المشترك **ما يحسش بحاجة** — الرد يوصله عادي
- بعد الـ30 ثانية البروكسي يجرّب السيرفر تاني — لو رجع يدخل الخدمة من جديد

**أرقام مهمة تظهر في الرسمة:** `allowed_fails: 3`، `cooldown: 30s`، `retries: 3`، `timeout: 600s`

---

## دياجرام 5: مخطط النشر (Deployment)

**النوع المقترح:** خريطة نشر بأيقونات بيئات.

1. **جهاز المطوّر (Windows)** — فولدر `proxy/` فيه:
   `config.yaml`, `docker-compose.yml`, `.env` (أسرار), `newkey.sh`, `docs/index.html`
2. سهم **scp / WinSCP** → **VPS (AWS EC2 — 54.152.241.251)**
   - `docker compose up -d` يشغّل: حاوية LiteLLM + حاوية Postgres (+ volume دائم `pgdata`)
   - Security Group: فتح بورت TCP 4000 (و 80/443 لو فيه دومين)
   - اختياري: حاوية **Caddy** قدّام البروكسي → HTTPS بدومين
3. سهم **git push** → **GitHub** → **GitHub Pages** ينشر `docs/index.html`
   → صفحة الهبوط العامة اللي بتجيب العملاء
4. سهم من صفحة الهبوط → زرار "اشترك" → تيليجرام/واتساب الأدمن → يرجع لدورة الاشتراك

---

## دياجرام 6: مكوّنات LiteLLM الداخلية (اختياري — Pipeline)

**النوع المقترح:** pipeline أفقي، الطلب بيعدّي على مراحل:

```
طلب وارد
  → [Auth: تحقق المفتاح من Postgres]
  → [Rate Limiter: rpm check]
  → [Router: least-busy selection من 12 deployment]
  → [HTTP client → سيرفر Qwen المختار]
  → [Stream relay: SSE للعميل]
  → [Spend Logger: كتابة الاستهلاك في Postgres]
رد صادر
```

كل مرحلة ممكن ترفض الطلب: Auth ترجّع `401`، الـRate Limiter يرجّع `429`،
والـRouter لو كل السيرفرات واقعة يرجّع `503`.

---

## عناصر بصرية موحّدة (Style Guide للصور)

- **الألوان:** خلفية غامقة `#0a0a14`، بنفسجي `#7c5cff` → موف `#c05cff` (البروكسي)،
  تركوازي `#00e0c6` (النجاح/الصحة)، أحمر للسيرفر الواقع — نفس هوية صفحة الهبوط
- **الأيقونات:** 👤 مشترك، 🔑 مفتاح، ⚖️ موزّع حِمل، 🗄️ قاعدة بيانات، 🖥️ سيرفر GPU، 🐳 Docker، ☁️ AWS
- **التسميات الثابتة:** `qwen-3.6` (الموديل)، `:4000` (بورت البروكسي)، `sk-...` (المفاتيح)، `LiteLLM`، `PostgreSQL`
- الأرقام الأساسية اللي تتكرر: **12 سيرفر، 3 باقات، 30 ثانية cooldown، 3 retries**

---

## English prompt-ready summary (لأدوات التوليد اللي بتفهم إنجليزي أحسن)

> A subscription-based AI API gateway. Architecture: multiple subscriber clients
> (each with a personal `sk-...` API key, using any OpenAI-compatible tool) send
> requests to a single LiteLLM proxy on an AWS VPS (port 4000). The proxy runs in
> Docker alongside PostgreSQL. Pipeline per request: authenticate key → enforce
> per-key rate limit (RPM) → least-busy load balancing across **12 independent
> Qwen 3.6 inference servers** (llama.cpp/vLLM, different IPs/ports) → stream the
> SSE response back → log token usage to Postgres. Failed backends get a 30s
> cooldown with automatic retry (up to 3) on healthy servers, invisible to the
> user. Admin issues/blocks keys via a shell script or the built-in dashboard
> (`/ui`). A separate animated landing page is hosted on GitHub Pages and funnels
> customers to Telegram/WhatsApp, where they buy a plan (Starter $5 / Pro $15 /
> Business $40) and receive their key.
