#!/bin/bash
set -euo pipefail

# Install Cilium CNI на kind cluster.
# Cilium заменяет kindnet и добавляет полноценный NetworkPolicy support
# (а также CiliumNetworkPolicy с L7 правилами, если нужно дальше).

CLUSTER_NAME="${CLUSTER_NAME:-ckad}"
CILIUM_VERSION="${CILIUM_VERSION:-1.16.5}"

echo "[1/5] Проверяю, что cluster '$CLUSTER_NAME' существует и доступен"
kubectl cluster-info --context "kind-${CLUSTER_NAME}" >/dev/null

echo "[2/5] Устанавливаю cilium CLI (если ещё не установлен)"
if ! command -v cilium >/dev/null 2>&1; then
  CILIUM_CLI_VERSION=$(curl -s https://raw.githubusercontent.com/cilium/cilium-cli/main/stable.txt)
  CLI_ARCH=amd64
  if [ "$(uname -m)" = "aarch64" ] || [ "$(uname -m)" = "arm64" ]; then CLI_ARCH=arm64; fi
  OS=$(uname | tr '[:upper:]' '[:lower:]')
  curl -L --fail --remote-name-all \
    "https://github.com/cilium/cilium-cli/releases/download/${CILIUM_CLI_VERSION}/cilium-${OS}-${CLI_ARCH}.tar.gz"
  sudo tar xzvfC "cilium-${OS}-${CLI_ARCH}.tar.gz" /usr/local/bin
  rm "cilium-${OS}-${CLI_ARCH}.tar.gz"
fi

echo "[3/5] Загружаю Cilium images в kind nodes (ускоряет старт)"
docker pull "quay.io/cilium/cilium:v${CILIUM_VERSION}"
kind load docker-image "quay.io/cilium/cilium:v${CILIUM_VERSION}" --name "$CLUSTER_NAME"

echo "[4/5] Устанавливаю Cilium"
cilium install \
  --version "${CILIUM_VERSION}" \
  --set kubeProxyReplacement=false \
  --set k8sServiceHost=ckad-control-plane \
  --set k8sServicePort=6443 \
  --set image.pullPolicy=IfNotPresent \
  --wait

echo "[5/5] Проверяю status"
cilium status --wait

echo
echo "Cilium установлен. Запусти ./verify.sh для sanity-check."
