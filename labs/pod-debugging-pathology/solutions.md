# Solutions

Не читай этот файл, пока не попробовал диагностировать каждый case самостоятельно.

---

## Case 01 — ImagePullBackOff

**Симптом**:

```
NAME                  READY   STATUS             RESTARTS   AGE
broken-01-imagepull   0/1     ImagePullBackOff   0          30s
```

**Где улики**:

```bash
kubectl describe pod broken-01-imagepull -n debug-lab | tail -20
```

В Events:

```
Failed to pull image "nginx:lattest": failed to resolve reference "docker.io/library/nginx:lattest":
  docker.io/library/nginx:lattest: not found
```

**Причина**: typo в имени тега. Должно быть `nginx:latest` или конкретная версия `nginx:1.27`. `lattest` не существует на Docker Hub → registry возвращает `not found` → kubelet retry'ит с экспоненциальным backoff'ом (`ErrImagePull` → `ImagePullBackOff`).

**Fix**:

```bash
kubectl set image pod/broken-01-imagepull -n debug-lab web=nginx:1.27
# или: отредактируй 01-imagepullbackoff.yaml и kubectl apply -f
```

**Best-practice**:

- Пин конкретной версии (`nginx:1.27.3`), не `latest` — иначе rollout'ы становятся недетерминированными
- `imagePullPolicy: IfNotPresent` для immutable тегов, чтобы не дёргать registry на каждом старте
- На приватных registry — `imagePullSecrets` (если бы typo был в registry URL, ошибка была бы `401 Unauthorized`)

---

## Case 02 — OOMKilled

**Симптом**:

```
NAME             READY   STATUS      RESTARTS   AGE
broken-02-oom    0/1     OOMKilled   3          90s
```

(`RESTARTS` растёт каждые ~30 секунд — restartPolicy: Always)

**Где улики**:

```bash
kubectl describe pod broken-02-oom -n debug-lab
```

В `Last State`:

```
Last State:     Terminated
  Reason:       OOMKilled
  Exit Code:    137
```

Exit code 137 = 128 + 9 (SIGKILL).

**Причина**: `stress --vm 1 --vm-bytes 200M` пытается аллоцировать 200 МБ, лимит контейнера — 64 Mi. Когда working set превышает limit, **kernel OOM killer внутри cgroup'ы** убивает процесс. Это не node-level OOM (нода жива), это **container memory cgroup hit**.

**Fix** — два варианта:

1. **Увеличить лимит** (если приложению реально нужно 200 Mi):

   ```yaml
   resources:
     limits:
       memory: 256Mi
   ```

2. **Снизить потребление** (если приложение протекает): уменьшить heap size, найти memory leak, добавить garbage tuning.

**Почему смотреть `--previous`**:

```bash
kubectl logs broken-02-oom -n debug-lab --previous
```

Когда kubelet рестартит контейнер, текущий `kubectl logs` показывает свежий instance. Stacktrace падения **предыдущего** instance — только через `--previous`. Это основной debugging-trick для crash-on-startup.

---

## Case 03 — CrashLoopBackOff

**Симптом**:

```
NAME                    READY   STATUS             RESTARTS      AGE
broken-03-crashloop     0/1     CrashLoopBackOff   5 (35s ago)   3m
```

**Где улики**:

```bash
kubectl logs broken-03-crashloop -n debug-lab
# starting up...
# loading config from /etc/app/config.yaml
# ERROR: config file not found, aborting
```

**Причина**: контейнер пишет stdout и завершается с exit code 1. `restartPolicy: Always` → kubelet рестартит. После каждого падения kubelet увеличивает backoff (10s, 20s, 40s, 80s, 160s, max 300s) — отсюда **CrashLoopBackOff**: pod не в loop'е, kubelet просто **ждёт перед следующей попыткой**.

**Fix** — depends on real cause. В этом lab-case это симуляция отсутствующего ConfigMap. Production-fix паттерн:

1. Создать ConfigMap с конфигом
2. Смонтировать его в pod через `volumeMounts`
3. Перезапустить pod

```bash
kubectl create configmap app-config -n debug-lab --from-literal=key=value
```

И добавить `volumeMounts` + `volumes` в spec.

**Killer-observation**: `CrashLoopBackOff` это **не статус контейнера**, а статус kubelet'а. Контейнер сейчас не запущен — он **выйден** и ждёт следующего рестарта. Поэтому `kubectl exec` в него не зайдёшь. Чтобы дебажить — используй `kubectl debug` с ephemeral container или измени command на `sleep 3600` чтобы container'у было где жить.

---

## Case 04 — Pending (Unschedulable)

**Симптом**:

```
NAME                  READY   STATUS    RESTARTS   AGE
broken-04-pending     0/1     Pending   0          1m
```

**Где улики**:

```bash
kubectl describe pod broken-04-pending -n debug-lab | tail -10
```

В Events:

```
Warning  FailedScheduling  default-scheduler  0/3 nodes are available:
  3 Insufficient memory, 3 Insufficient cpu. preemption: 0/3 nodes are available:
  3 No preemption victims found for incoming pod.
```

**Причина**: pod запрашивает 8 CPU и 100Gi RAM. На kind-кластере у каждой ноды максимум ~2 CPU и ~8 GiB. Scheduler перебирает ноды, на каждой проверяет `Allocatable >= request`, нигде не сходится → pod остаётся в Pending.

**Fix** — два пути:

1. **Уменьшить requests** до реальных потребностей:

   ```yaml
   resources:
     requests:
       cpu: 100m
       memory: 128Mi
   ```

2. **Дать кластеру больше ресурсов** (увеличить Docker memory/CPU, добавить ноды). На kind это `kind delete` + пересоздание с большими настройками Docker'а.

**Почему важно**: requests это **scheduling reservation**, не "сколько pod использует". Завышенные requests блокируют scheduling. Заниженные requests приводят к eviction'у под нагрузкой. CKAD-минимум — уметь это балансировать.

---

## Сводная таблица отладочных команд

| Симптом | Первая команда |
|---|---|
| `ImagePullBackOff` / `ErrImagePull` | `kubectl describe pod` → секция Events |
| `OOMKilled` (exit 137) | `kubectl describe pod` → Last State, `kubectl logs --previous` |
| `CrashLoopBackOff` | `kubectl logs --previous`, `kubectl get events` |
| `Pending` | `kubectl describe pod` → Events (FailedScheduling) |
| `ContainerCreating` (stuck) | `kubectl describe pod` → секция Events (volume mount, secret missing) |
| `Running` но 0/1 Ready | `kubectl describe pod` → Conditions, readiness probe failures |
