# Lab 1 — kind cluster bootstrap

Базовый kind-кластер для всех последующих CKAD labs. Multi-node (control plane + 2 worker), Cilium CNI с поддержкой NetworkPolicy, metrics-server для `kubectl top`.

Эта lab — фундамент. Остальные три предполагают, что кластер из неё уже запущен.

## Что получится в итоге

- kind cluster `ckad` на Kubernetes **v1.35**
- 3 ноды: `ckad-control-plane`, `ckad-worker`, `ckad-worker2`
- CNI: **Cilium 1.16+** (вместо kindnet)
- metrics-server для `kubectl top nodes / pods`
- Корректно работающий DNS (CoreDNS)

## Предусловия

- Docker (или OrbStack/colima на macOS) запущен и работает
- 4+ ГБ свободной памяти, 4+ vCPU выделено Docker'у
- `curl`, `bash`, `tar`, `sudo` доступны

## Шаг 1 — установка kind

macOS (Homebrew):

```bash
brew install kind kubectl
```

Linux:

```bash
# kind
[ "$(uname -m)" = "x86_64" ] && KIND_ARCH=amd64 || KIND_ARCH=arm64
curl -Lo ./kind "https://kind.sigs.k8s.io/dl/v0.27.0/kind-linux-${KIND_ARCH}"
chmod +x ./kind
sudo mv ./kind /usr/local/bin/kind

# kubectl
curl -LO "https://dl.k8s.io/release/v1.35.0/bin/linux/${KIND_ARCH}/kubectl"
chmod +x kubectl && sudo mv kubectl /usr/local/bin/
```

Windows (Chocolatey, в admin PowerShell):

```powershell
choco install kind kubernetes-cli
```

Проверка:

```bash
kind version
kubectl version --client
```

## Шаг 2 — создание кластера

```bash
kind create cluster --config kind-config.yaml --name ckad
```

Что делает `kind-config.yaml`:

- 1 control-plane + 2 worker
- `disableDefaultCNI: true` — отключает kindnet. **Без этого NetworkPolicy не работают**, т.к. kindnet их игнорирует
- `podSubnet` / `serviceSubnet` — фиксируем CIDR'ы (Cilium это ожидает)
- На control-plane навешиваем label `ingress-ready=true` и пробрасываем порты 80→8080, 443→8443 — пригодится для Ingress labs
- Worker'ы помечены labels `tier=app` и `tier=data` — позже используем в nodeSelector / NetworkPolicy экспериментах

После `kind create cluster` ноды будут **NotReady** — это нормально, CNI ещё не установлен:

```bash
kubectl get nodes
# NAME                 STATUS     ROLES           AGE   VERSION
# ckad-control-plane   NotReady   control-plane   1m    v1.35.0
# ckad-worker          NotReady   <none>          1m    v1.35.0
# ckad-worker2         NotReady   <none>          1m    v1.35.0
```

## Шаг 3 — установка Cilium CNI

```bash
chmod +x install-cilium.sh
./install-cilium.sh
```

Скрипт делает:

1. Скачивает cilium CLI, если его нет
2. Pull'ит образ `cilium:v1.16.5` и `kind load`'ает в ноды (не качаем 5 раз)
3. `cilium install --wait`
4. `cilium status --wait`

Через 1–2 минуты ноды переходят в **Ready**.

### Pitfall: kindnet vs Cilium

Если ты пропустишь `disableDefaultCNI: true` и потом установишь Cilium **поверх** kindnet, у тебя будут **два CNI-плагина** в одной сети — pods могут получить IP, но трафик пойдёт криво (двойное NAT, теряющиеся пакеты). NetworkPolicy при этом всё равно работать не будут, потому что kindnet их не enforce'ит, а часть трафика будет идти через него.

Если уже создал cluster без `disableDefaultCNI` — снеси (`kind delete cluster --name ckad`) и пересоздай. Дешевле, чем разбираться.

## Шаг 4 — metrics-server

Без `--kubelet-insecure-tls` metrics-server в kind'е не стартует (self-signed kubelet certs):

```bash
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml

# Патчим, чтобы пропускал kubelet TLS verification (kind специфика)
kubectl patch -n kube-system deployment metrics-server --type=json \
  -p='[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'

kubectl -n kube-system rollout status deployment metrics-server
```

Подожди ~30 секунд и:

```bash
kubectl top nodes
kubectl top pods -A
```

## Шаг 5 — verification

```bash
chmod +x verify.sh
./verify.sh
```

Скрипт проверяет:

- `kubectl version` (server v1.35)
- 3 ноды в Ready
- Все system pods в Running
- Cilium status OK
- DNS работает (busybox nslookup kubernetes.default)
- metrics-server отвечает

Если что-то не green — смотри events:

```bash
kubectl get events -A --sort-by=.lastTimestamp | tail -20
```

## Cleanup

Когда лабы закончены:

```bash
kind delete cluster --name ckad
```

Это удаляет Docker-контейнеры нод. Volumes/networks подчистятся автоматически.

## Учебные observations

- **CNI это не опция**: без CNI pods не получат IP, ноды останутся NotReady. kind поставляется с минимальным kindnet, который не support'ит NetworkPolicy — для CKAD это блокер.
- **kind грузит образ один раз на ноду**: используй `kind load docker-image` чтобы не качать многогигабайтные image 3 раза с registry.
- **kubeProxyReplacement=false**: Cilium умеет полностью заменить kube-proxy через eBPF, но для CKAD-учёбы оставляем дефолт — иначе observations типа "kube-proxy iptables rules" будут невидимы.
- **metrics-server в kind требует `--kubelet-insecure-tls`**: kubelet в kind использует self-signed cert, который metrics-server по умолчанию reject'ит. На production кластерах cert валидный — этот патч там не нужен.
