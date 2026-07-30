# Qwen 3.6 Proxy (LiteLLM)

بروكسي واحد قدّام الـ12 سيرفر Qwen 3.6 بتاعتك. بيوزّع الطلبات عليهم كلهم،
بيدّي كل مشترك مفتاح خاص بيه مع حد استخدام (rate limit)، وبيتتبّع الاستهلاك،
وبيدعم streaming. المشتركين بيتعاملوا معاه كأنه OpenAI عادي.

> 📘 **للنشر خطوة بخطوة** (VPS + Docker + الدومين + GitHub Pages) شوف **[GUIDE.md](GUIDE.md)**.
> 🌐 **صفحة الهبوط المتحركة** في **[`docs/index.html`](docs/index.html)** — جاهزة للنشر على GitHub Pages.

```
المشترك (أي OpenAI client)
        │  model = "qwen-3.6"
        ▼
  LiteLLM Proxy  ──►  توزيع على الـ12 سيرفر + cooldown للفاشل
  (VPS :4000)          + مفاتيح + rate limit + تتبّع استخدام
```

---

## 1) التشغيل على الـVPS (54.152.241.251)

محتاج Docker + Docker Compose. لو مش متسطبين:

```bash
curl -fsSL https://get.docker.com | sh
```

بعدين ارفع الفولدر ده على الـVPS وشغّل:

```bash
cd proxy
docker compose up -d
```

استنى دقيقة (أول مرة بيسطب الجداول في قاعدة البيانات)، وتأكد إنه شغّال:

```bash
docker compose logs -f litellm
curl http://localhost:4000/health/liveliness
```

**افتح البورت 4000** في الـfirewall/Security Group بتاع الـVPS (AWS: زوّد
Inbound rule على TCP 4000).

---

## 2) إصدار مفاتيح للمشتركين

```bash
chmod +x newkey.sh

./newkey.sh "ahmed" 20 30      # أحمد: 20 طلب/دقيقة، صالح 30 يوم
./newkey.sh "sara" 10          # سارة: 10 طلب/دقيقة، من غير تاريخ انتهاء
```

هيطبعلك المفتاح (`sk-...`) اللي تديه للمشترك.

**البيانات اللي تبعتها للمشترك:**

| الحاجة | القيمة |
|--------|--------|
| Base URL | `http://54.152.241.251:4000/v1` |
| API Key | المفتاح اللي طلع من `newkey.sh` |
| Model | `qwen-3.6` |

---

## 3) المشترك بيستخدمه إزاي

أي أداة بتدعم OpenAI (Python، curl، Cherry Studio، ChatBox، Open WebUI...):

```bash
curl http://54.152.241.251:4000/v1/chat/completions \
  -H "Authorization: Bearer sk-مفتاح-المشترك" \
  -H "Content-Type: application/json" \
  -d '{
    "model": "qwen-3.6",
    "messages": [{"role":"user","content":"إزيك؟"}],
    "stream": true
  }'
```

بايثون:

```python
from openai import OpenAI
client = OpenAI(base_url="http://54.152.241.251:4000/v1", api_key="sk-مفتاح-المشترك")
r = client.chat.completions.create(
    model="qwen-3.6",
    messages=[{"role": "user", "content": "إزيك؟"}],
    stream=True,
)
for chunk in r:
    print(chunk.choices[0].delta.content or "", end="")
```

---

## 4) الإدارة والمتابعة

- **الـ Dashboard:** افتح `http://54.152.241.251:4000/ui` ودخّل الـ `LITELLM_MASTER_KEY`
  (من ملف `.env`). من هناك تشوف كل المفاتيح، الاستهلاك، وتوقف/تفعّل أي مفتاح.

- **إيقاف مفتاح مشترك (لو خلص اشتراكه ولا اتأخر في الدفع):**
  ```bash
  curl -X POST http://localhost:4000/key/block \
    -H "Authorization: Bearer $LITELLM_MASTER_KEY" \
    -H "Content-Type: application/json" \
    -d '{"key": "sk-مفتاح-المشترك"}'
  ```

- **حذف مفتاح نهائيًا:**
  ```bash
  curl -X POST http://localhost:4000/key/delete \
    -H "Authorization: Bearer $LITELLM_MASTER_KEY" \
    -H "Content-Type: application/json" \
    -d '{"keys": ["sk-مفتاح-المشترك"]}'
  ```

- **متابعة استهلاك مفتاح:**
  ```bash
  curl -X GET "http://localhost:4000/key/info?key=sk-مفتاح-المشترك" \
    -H "Authorization: Bearer $LITELLM_MASTER_KEY"
  ```

- **صحة السيرفرات الـ12:**
  ```bash
  curl http://localhost:4000/health \
    -H "Authorization: Bearer $LITELLM_MASTER_KEY"
  ```

---

## ملاحظات مهمة

1. **الأمان:** خلّي المشتركين يوصلوا للبورت 4000 بس. متديش الـ `master_key`
   لأي حد — ده مفتاحك انت للإدارة. كل مشترك ياخد مفتاح `sk-...` من `newkey.sh`.

2. **HTTPS (منصوح بيه):** لو هتوزّع لناس كتير، حط Nginx أو Caddy قدّام البروكسي
   عشان تشغّل دومين + شهادة SSL بدل الـ IP الصريح. أقدر أظبطهولك لو عايز.

3. **عدد السيرفرات:** اللستة فيها **12 سيرفر** (انت قلت 11) — بص في `config.yaml`
   لو فيه واحد مكرر أو غلط واحذفه. السيرفرات #9 و #11 ليهم نفس اسم الموديل بس
   IP مختلف — عادي، بيتعاملوا كسيرفرين منفصلين.

4. **لو سيرفر وقع:** LiteLLM بيوقفه مؤقتًا 30 ثانية ويوزّع على الباقي تلقائيًا،
   والمشترك مش هيحس بحاجة طول ما فيه سيرفر واحد شغّال على الأقل.

5. **rate limit:** حاليًا محسوب بالطلبات في الدقيقة (`rpm`). تقدر كمان تحط حد
   للتوكِنز (`tpm_limit`) أو حد أقصى للصرف (`max_budget`) وقت إنشاء المفتاح.
