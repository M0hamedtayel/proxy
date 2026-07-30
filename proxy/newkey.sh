#!/usr/bin/env bash
# =====================================================================
#  إصدار مفتاح اشتراك جديد لمشترك
#  الاستخدام:
#     ./newkey.sh "اسم المشترك" [rpm] [عدد الأيام]
#  مثال:  ./newkey.sh "ahmed" 20 30
#     -> مفتاح لأحمد، 20 طلب/دقيقة، صالح 30 يوم
#  لو سبت rpm أو الأيام فاضيين: rpm=20 و بدون تاريخ انتهاء
# =====================================================================
set -euo pipefail

# حمّل المفتاح الرئيسي من .env
source "$(dirname "$0")/.env"

HOST="http://localhost:4000"          # لو بتشغّل من جهاز تاني غيّرها لـ IP الـVPS
NAME="${1:-user}"
RPM="${2:-20}"
DAYS="${3:-}"

DUR_ARG=""
if [[ -n "$DAYS" ]]; then
  DUR_ARG=",\"duration\":\"${DAYS}d\""
fi

RESP=$(curl -s -X POST "$HOST/key/generate" \
  -H "Authorization: Bearer $LITELLM_MASTER_KEY" \
  -H "Content-Type: application/json" \
  -d "{
        \"models\": [\"qwen-3.6\"],
        \"rpm_limit\": ${RPM},
        \"key_alias\": \"${NAME}\",
        \"metadata\": {\"subscriber\": \"${NAME}\"}
        ${DUR_ARG}
      }")

KEY=$(echo "$RESP" | grep -o '"key":"[^"]*"' | head -1 | cut -d'"' -f4)

if [[ -z "$KEY" ]]; then
  echo "فشل إنشاء المفتاح. الرد:"
  echo "$RESP"
  exit 1
fi

echo "============================================"
echo " مشترك : $NAME"
echo " المفتاح: $KEY"
echo " الحد   : $RPM طلب/دقيقة"
[[ -n "$DAYS" ]] && echo " ينتهي : بعد $DAYS يوم"
echo "============================================"
echo "الموديل اللي يستخدموه: qwen-3.6"
echo "الـ base URL اللي يدّوه لأي أداة OpenAI:"
echo "   http://54.152.241.251:4000/v1"
