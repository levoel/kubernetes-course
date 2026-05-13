#!/bin/bash
set -euo pipefail

# Запускает N HTTP-запросов к Service web.canary-lab из временного pod'а.
# Парсит заголовок Server: nginx/<VERSION> чтобы определить, к какому track'у
# попал запрос. Считает распределение и выводит summary.
#
# Usage:
#   ./traffic-test.sh            # 100 requests, default
#   N=500 ./traffic-test.sh      # 500 requests

NS="${NS:-canary-lab}"
N="${N:-100}"

STABLE_VERSION="${STABLE_VERSION:-1.25.5}"
CANARY_VERSION="${CANARY_VERSION:-1.27.3}"

echo "[*] Запускаю $N HTTP-запросов к web.$NS из временного pod'а"
echo "[*] stable=nginx/$STABLE_VERSION  canary=nginx/$CANARY_VERSION"
echo

# Используем kubectl run --rm --restart=Never с curlimages/curl для замеров.
# Один pod, N циклов внутри — иначе мы бы тратили секунды на pod startup.
RAW=$(kubectl run -n "$NS" --rm -i --restart=Never \
  --image=curlimages/curl:8.10.1 traffic-tester -- \
  sh -c "for i in \$(seq 1 $N); do curl -sI --max-time 2 http://web/ | grep -i '^Server:' || echo 'Server: ERROR'; done" \
  2>/dev/null | tr -d '\r')

STABLE=$(echo "$RAW" | grep -c "nginx/$STABLE_VERSION" || true)
CANARY=$(echo "$RAW" | grep -c "nginx/$CANARY_VERSION" || true)
ERR=$(echo "$RAW" | grep -c "ERROR" || true)
TOTAL=$((STABLE + CANARY + ERR))

if [ "$TOTAL" -eq 0 ]; then
  echo "FAIL: ноль ответов. Проверь kubectl get pods -n $NS"
  exit 1
fi

PCT_STABLE=$(awk "BEGIN {printf \"%.1f\", $STABLE*100/$TOTAL}")
PCT_CANARY=$(awk "BEGIN {printf \"%.1f\", $CANARY*100/$TOTAL}")
PCT_ERR=$(awk "BEGIN {printf \"%.1f\", $ERR*100/$TOTAL}")

echo "=== Traffic distribution ($TOTAL responses) ==="
printf "  stable (nginx/%s):  %4d  (%s%%)\n"  "$STABLE_VERSION" "$STABLE" "$PCT_STABLE"
printf "  canary (nginx/%s):  %4d  (%s%%)\n"  "$CANARY_VERSION" "$CANARY" "$PCT_CANARY"
printf "  errors:              %4d  (%s%%)\n" "$ERR" "$PCT_ERR"
echo

# Expected ratio = canary_replicas / (canary_replicas + stable_replicas)
CANARY_R=$(kubectl get deploy web-canary -n "$NS" -o jsonpath='{.status.readyReplicas}' || echo 0)
STABLE_R=$(kubectl get deploy web-stable -n "$NS" -o jsonpath='{.status.readyReplicas}' || echo 0)
if [ "$STABLE_R" -gt 0 ] || [ "$CANARY_R" -gt 0 ]; then
  EXPECTED=$(awk "BEGIN {printf \"%.1f\", $CANARY_R*100/($CANARY_R+$STABLE_R)}")
  echo "Expected canary share (by replicas $CANARY_R/$(($CANARY_R+$STABLE_R))): ${EXPECTED}%"
  echo "Observed: ${PCT_CANARY}%"
fi
