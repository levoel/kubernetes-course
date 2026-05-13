#!/bin/bash
set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-ckad}"
CTX="kind-${CLUSTER_NAME}"

echo "=== kubectl version ==="
kubectl version --context "$CTX" --output=yaml | grep -E "gitVersion|platform" || true
echo

echo "=== Nodes (ожидается 3 в Ready) ==="
kubectl get nodes --context "$CTX" -o wide
echo

NODE_COUNT=$(kubectl get nodes --context "$CTX" --no-headers | wc -l | tr -d ' ')
READY_COUNT=$(kubectl get nodes --context "$CTX" --no-headers | grep -c " Ready " || true)
if [ "$NODE_COUNT" != "3" ] || [ "$READY_COUNT" != "3" ]; then
  echo "FAIL: ожидалось 3 ноды в Ready, получили nodes=$NODE_COUNT ready=$READY_COUNT"
  exit 1
fi

echo "=== System Pods (всё должно быть Running / Completed) ==="
kubectl get pods -A --context "$CTX"
echo

NOT_OK=$(kubectl get pods -A --context "$CTX" --no-headers | awk '$4 != "Running" && $4 != "Completed" {print}' | wc -l | tr -d ' ')
if [ "$NOT_OK" != "0" ]; then
  echo "WARN: $NOT_OK pods не в Running/Completed (могут ещё подниматься, подожди 30s и повтори)"
fi

echo "=== Cilium status ==="
if command -v cilium >/dev/null 2>&1; then
  cilium status --wait --wait-duration 30s || echo "WARN: cilium status вернул не-zero"
else
  echo "SKIP: cilium CLI не установлен"
fi
echo

echo "=== Metrics-server (для kubectl top) ==="
if kubectl get deploy -n kube-system metrics-server --context "$CTX" >/dev/null 2>&1; then
  echo "metrics-server установлен. Проверяю kubectl top nodes (после warm-up ~30s):"
  kubectl top nodes --context "$CTX" || echo "WARN: top пока не отвечает, подожди ~30s"
else
  echo "INFO: metrics-server не установлен. Установи: kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml"
fi
echo

echo "=== DNS sanity (busybox nslookup kubernetes) ==="
kubectl run --context "$CTX" --rm -i --restart=Never dns-test \
  --image=busybox:1.36 \
  -- nslookup kubernetes.default 2>&1 | tail -n 10 || true

echo
echo "OK: cluster живой."
