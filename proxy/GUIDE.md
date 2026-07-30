# دليل النشر الكامل — Qwen 3.6 Proxy

دليل خطوة بخطوة من الصفر: تشغيل البروكسي على الـVPS، فتح البورت، إصدار
المفاتيح، إضافة دومين + SSL (اختياري)، ونشر صفحة الهبوط على GitHub Pages.

---

## المحتويات
1. [المتطلبات](#1-المتطلبات)
2. [رفع الملفات على الـVPS](#2-رفع-الملفات-على-الـvps)
3. [تسطيب Docker](#3-تسطيب-docker)
4. [تشغيل البروكسي](#4-تشغيل-البروكسي)
5. [فتح البورت في AWS](#5-فتح-البورت-في-aws)
6. [التأكد إن كل حاجة شغّالة](#6-التأكد-إن-كل-حاجة-شغّالة)
7. [إصدار مفاتيح للمشتركين](#7-إصدار-مفاتيح-للمشتركين)
8. [دومين + HTTPS (اختياري لكن منصوح بيه)](#8-دومين--https-اختياري-لكن-منصوح-بيه)
9. [نشر صفحة الهبوط على GitHub Pages](#9-نشر-صفحة-الهبوط-على-github-pages)
10. [الصيانة وحل المشاكل](#10-الصيانة-وحل-المشاكل)

---

## 1) المتطلبات

- VPS شغّال (بتاعك: `54.152.241.251`) — Ubuntu 22.04 أو أحدث.
- وصول SSH للـVPS.
- الـ12 سيرفر Qwen شغّالين ومتاحين من الإنترنت (اللي في `config.yaml`).

---

## 2) رفع الملفات على الـVPS

من جهازك (PowerShell على ويندوز)، ارفع فولدر `proxy` كله:

```powershell
scp -r "C:\Users\Mohamed Gaber\Desktop\proxy" ubuntu@54.152.241.251:~/
```

> لو بتستخدم WinSCP (موجود عندك): افتحه، اتصل بالـVPS، واسحب فولدر `proxy`
> لجوّه الـhome. **متنساش ترفع ملف `.env`** — هو المخفي بس ضروري.

بعدين ادخل على الـVPS:

```bash
ssh ubuntu@54.152.241.251
cd ~/proxy
```

---

## 3) تسطيب Docker

```bash
curl -fsSL https://get.docker.com | sh
sudo usermod -aG docker $USER      # عشان تشغّل دوكر من غير sudo
newgrp docker                      # يفعّل الصلاحية في الجلسة الحالية
```

اتأكد إنه اشتغل:

```bash
docker --version
docker compose version
```

---

## 4) تشغيل البروكسي

```bash
cd ~/proxy
docker compose up -d
```

أول تشغيل بياخد دقيقة تقريبًا (بينزّل الـimages ويعمل جداول قاعدة البيانات).
تابع اللوجز:

```bash
docker compose logs -f litellm
```

لما تشوف سطر زي `Uvicorn running on http://0.0.0.0:4000` يبقى شغّال. اطلع بـ`Ctrl+C`
(ده بيوقف عرض اللوج بس، مش البروكسي).

---

## 5) فتح البورت في AWS

البروكسي بيسمع على البورت **4000**. لازم تفتحه في الـSecurity Group:

1. افتح AWS Console → EC2 → Instances → اختار الـinstance بتاعك.
2. تحت **Security** → اضغط على الـSecurity Group.
3. **Edit inbound rules** → **Add rule**:
   - Type: `Custom TCP`
   - Port range: `4000`
   - Source: `0.0.0.0/0` (أي حد) — أو حدّد IPs معيّنة لو عايز تأمين أكتر.
4. **Save rules**.

> لو مفعّل `ufw` على الـVPS نفسه كمان: `sudo ufw allow 4000/tcp`

---

## 6) التأكد إن كل حاجة شغّالة

**فحص حياة البروكسي:**
```bash
curl http://localhost:4000/health/liveliness
# المفروض يرجّع: "I'm alive!"
```

**فحص صحة الـ12 سيرفر:**
```bash
curl http://localhost:4000/health \
  -H "Authorization: Bearer $(grep LITELLM_MASTER_KEY .env | cut -d= -f2)"
```
بيوريك أنهي سيرفرات `healthy` وأنهي `unhealthy`.

**اختبار طلب فعلي من برّه (من جهازك):**
```bash
curl http://54.152.241.251:4000/v1/chat/completions \
  -H "Authorization: Bearer <MASTER_KEY من .env>" \
  -H "Content-Type: application/json" \
  -d '{"model":"qwen-3.6","messages":[{"role":"user","content":"قول أهلاً"}]}'
```

---

## 7) إصدار مفاتيح للمشتركين

```bash
chmod +x newkey.sh

./newkey.sh "ahmed" 20 30      # 20 طلب/دقيقة، صالح 30 يوم
./newkey.sh "sara" 10          # 10 طلب/دقيقة، بدون انتهاء
```

المشترك ياخد:
- **Base URL:** `http://54.152.241.251:4000/v1` (أو الدومين لو ظبطته)
- **API Key:** المفتاح اللي طلع
- **Model:** `qwen-3.6`

**إدارة المفاتيح:** كل التفاصيل (إيقاف / حذف / متابعة استهلاك) موجودة في
`README.md`، أو من الـDashboard على `http://54.152.241.251:4000/ui`.

---

## 8) دومين + HTTPS (اختياري لكن منصوح بيه)

بدل ما تدّي الناس IP + HTTP، الأفضل دومين بشهادة SSL. أسهل طريقة: **Caddy**
(بيجيب الشهادة أوتوماتيك من Let's Encrypt).

1. وجّه دومين (مثلاً `api.yourdomain.com`) لـIP الـVPS (A record → `54.152.241.251`).
2. زوّد ملف `Caddyfile` جنب `docker-compose.yml`:

   ```
   api.yourdomain.com {
       reverse_proxy litellm:4000
   }
   ```

3. زوّد خدمة Caddy في `docker-compose.yml`:

   ```yaml
     caddy:
       image: caddy:2
       restart: always
       ports:
         - "80:80"
         - "443:443"
       volumes:
         - ./Caddyfile:/etc/caddy/Caddyfile:ro
         - caddy_data:/data
       depends_on:
         - litellm
   ```
   وزوّد `caddy_data:` تحت `volumes:` في آخر الملف.

4. افتح بورت **80 و 443** في الـSecurity Group، وبعدين:
   ```bash
   docker compose up -d
   ```

دلوقتي المشتركين يستخدموا `https://api.yourdomain.com/v1` — أنضف وأأمن، وتقدر
تقفل البورت 4000 من برّه.

---

## 9) نشر صفحة الهبوط على GitHub Pages

صفحة الهبوط المتحركة في فولدر `docs/index.html` — جاهزة للنشر.

### الخطوات:

1. **اعمل ريبو على GitHub** (مثلاً `qwen-proxy-landing`) — خلّيه Public.

2. من فولدر `proxy` على جهازك:
   ```bash
   cd "C:\Users\Mohamed Gaber\Desktop\proxy"
   git init
   git add docs/
   git commit -m "Add landing page"
   git branch -M main
   git remote add origin https://github.com/<اسمك>/qwen-proxy-landing.git
   git push -u origin main
   ```

   > **مهم:** `.gitignore` بيمنع رفع `.env` (أسرارك) — ده مقصود. متشيلهوش.
   > لو عايز ترفع صفحة الهبوط بس، ممكن ترفع فولدر `docs/` لوحده.

3. في GitHub: **Settings** → **Pages**:
   - **Source:** `Deploy from a branch`
   - **Branch:** `main` → **Folder:** `/docs` → **Save**.

4. استنى دقيقتين، والصفحة هتطلع على:
   ```
   https://<اسمك>.github.io/qwen-proxy-landing/
   ```

### تعديل الصفحة قبل النشر:
افتح `docs/index.html` وغيّر:
- **رابط التواصل** (تيليجرام/واتساب) في زراير "اشترك دلوقتي" — دوّر على `REPLACE_CONTACT`.
- **الأسعار** في قسم الباقات — دوّر على `data-price`.
- **الـ Base URL** لو ظبطت دومين — دوّر على `54.152.241.251`.

---

## 10) الصيانة وحل المشاكل

| المشكلة | الحل |
|---------|------|
| البروكسي مش بيرد | `docker compose logs litellm` وشوف الخطأ |
| كل السيرفرات `unhealthy` | اتأكد إن سيرفرات Qwen شغّالة ومتاحة من الـVPS (`curl http://IP:PORT/v1/models`) |
| مفتاح مشترك مش شغّال | اتأكد إنه مش `blocked` أو منتهي: `/key/info?key=...` |
| عايز تعيد التشغيل | `docker compose restart` |
| عايز توقف كله | `docker compose down` (البيانات بتفضل محفوظة) |
| تحديث LiteLLM لأحدث نسخة | `docker compose pull && docker compose up -d` |
| نسخة احتياطية من المفاتيح | البيانات في volume اسمه `pgdata` — اعمل backup بـ`docker compose exec db pg_dump -U litellm litellm > backup.sql` |

**أوامر سريعة:**
```bash
docker compose ps            # حالة الخدمات
docker compose logs -f       # كل اللوجز
docker compose restart       # إعادة تشغيل
docker compose down          # إيقاف
docker compose up -d         # تشغيل
```
