# Lab 4 — Canary deployment pattern

Реализуем canary deployment через **two Deployments, one Service**: stable-версия nginx 1.25 (9 replicas) и canary 1.27 (1 replica) висят за одним Service'ом. Доля canary-трафика определяется соотношением replicas. На этой lab'е увидим **главное ограничение** vanilla Kubernetes-canary: трафик распределяется **статистически**, не точно.

Этого паттерна часто хватает для не-критичных rollout'ов. Для precise weighted routing (50/50, 5/95 с гарантией) — Istio / Linkerd / Argo Rollouts.

## Предусловия

- kind-кластер из `kind-cluster-bootstrap` запущен
- `kubectl` в PATH

## Идея паттерна

```
       ┌────────────────────────────────────────┐
       │  Service: web                          │
       │  selector: app=web   (без track)       │
       └────────┬─────────────────────┬─────────┘
                │                     │
                ▼                     ▼
        9 stable pods           1 canary pod
        (nginx 1.25.5)         (nginx 1.27.3)
        track=stable           track=canary

   Service видит 10 endpoints, kube-proxy раскидывает запросы
   приблизительно равномерно по endpoint'ам → canary получает ~1/10 трафика.
```

Ключевая деталь — **selector у Service**: `app: web` без `track`. Поэтому он матчит **обе** Deployment'ы как валидные backend'ы.

## Шаг 1 — deploy

```bash
kubectl apply -f 01-production-deployment.yaml
kubectl apply -f 02-canary-deployment.yaml
kubectl apply -f 03-service.yaml

kubectl get deploy,svc,endpoints -n canary-lab
```

Должно быть:

```
deploy/web-stable   9/9    READY
deploy/web-canary   1/1    READY
service/web         ClusterIP
endpoints/web                10 IPs
```

Если `endpoints/web` показывает **меньше 10 IP'шек** — какой-то pod ещё стартует или у Service неправильный selector. Проверь:

```bash
kubectl describe svc web -n canary-lab
kubectl get pods -n canary-lab -L track --show-labels
```

## Шаг 2 — baseline traffic test (10% canary)

```bash
chmod +x traffic-test.sh
./traffic-test.sh
```

Ожидаемый вывод (плюс-минус):

```
=== Traffic distribution (100 responses) ===
  stable (nginx/1.25.5):    88  (88.0%)
  canary (nginx/1.27.3):    12  (12.0%)
  errors:                    0  (0.0%)

Expected canary share (by replicas 1/10): 10.0%
Observed: 12.0%
```

Прогоны разный раз будут давать разный результат: 7%, 14%, 9%, 11% — это нормально. **kube-proxy не делает weighted round-robin** — он использует statistical probability через `iptables -m statistic --probability <p>` (или эквивалент в IPVS / eBPF), и при малом N тебя кидает в обе стороны.

Прогони 5 раз — увидишь разброс:

```bash
for i in 1 2 3 4 5; do ./traffic-test.sh | grep Observed; done
```

Чтобы стабильнее — увеличь N:

```bash
N=2000 ./traffic-test.sh
```

С N=2000 разброс будет ±2%, потому что закон больших чисел.

## Шаг 3 — увеличиваем canary до 25%

```bash
kubectl scale deploy/web-canary -n canary-lab --replicas=3

# Подожди, пока scale up завершится
kubectl rollout status deploy/web-canary -n canary-lab

./traffic-test.sh
# Expected: ~25% canary (3 из 12 endpoints)
```

Ожидание подтвердится: stable replicas стали 9, canary 3, total 12, доля canary 3/12 = 25%.

### Pitfall #1 — discrete steps

Мы не можем получить **ровно 30%** трафика на canary с 9 stable replicas. Возможные доли:

- 1/10 = 10%
- 2/11 = 18.2%
- 3/12 = 25%
- 5/14 = 35.7%

Хочешь 30% точно — поднимай stable до 14, canary до 6 (6/20 = 30%). Это дорого по ресурсам и неудобно для small rollouts. Это разница между coarse-grained и fine-grained traffic split.

## Шаг 4 — promotion

Когда canary валиден — продвигаем его в stable. Два подхода:

### Approach A — обновить image у stable deployment

```bash
kubectl set image deploy/web-stable -n canary-lab nginx=nginx:1.27.3
kubectl rollout status deploy/web-stable -n canary-lab

# Удаляем canary deployment, он больше не нужен
kubectl delete deploy web-canary -n canary-lab

./traffic-test.sh
# Expected: 100% stable, 0% canary (canary version pods gone)
```

Преимущество — гарантированно убрали старую версию. Недостаток — во время rollout'а Service временно отдаёт и старую, и новую версию stable, плюс ещё canary живёт.

### Approach B — постепенный shift (5% → 25% → 50% → 100%)

```bash
# 5% canary
kubectl scale deploy/web-canary -n canary-lab --replicas=1
kubectl scale deploy/web-stable -n canary-lab --replicas=19

# Через X минут, если метрики ОК → 25%
kubectl scale deploy/web-canary -n canary-lab --replicas=4
kubectl scale deploy/web-stable -n canary-lab --replicas=12

# и так далее
```

Этот flow обычно делают через CD-tool (Argo Rollouts, Flagger), не руками.

## Шаг 5 — rollback

Если canary показала проблемы — мгновенный rollback:

```bash
kubectl scale deploy/web-canary -n canary-lab --replicas=0
```

Endpoints у Service'а перестают включать canary pods через ~5 секунд (endpoints controller + kube-proxy sync). С этого момента 100% трафика идёт на stable.

```bash
./traffic-test.sh
# Все запросы попадают на stable
```

## Шаг 6 — почему ratio не precise (deep dive)

Сделай:

```bash
kubectl get endpoints web -n canary-lab -o yaml | grep -c "ip:"
```

Например, 10 endpoint'ов. Что делает kube-proxy в `iptables` режиме (упрощённо):

```
chain KUBE-SVC-WEB:
  -m statistic --mode random --probability 0.10 -j ENDPOINT_1   # 10%
  -m statistic --mode random --probability 0.111 -j ENDPOINT_2  # 10% от оставшихся 90%
  -m statistic --mode random --probability 0.125 -j ENDPOINT_3
  ...
  -j ENDPOINT_10                                                 # последний без вероятности
```

Каждый эндпойнт получает **~1/10 запросов**, но это **независимая статистика на каждое подключение**. При 100 запросах биномиальное распределение даёт стандартное отклонение ~3% — отсюда наблюдаемый разброс 7–13%.

В **IPVS** режиме точнее, есть алгоритмы `wrr` (weighted round-robin), но Kubernetes Service не передаёт вес — каждый endpoint всё равно равноценен.

**Что значит "precise canary"** в production:

- **Istio** / Linkerd: VirtualService с явными weights — `host-header-aware`, реально 5% / 95% при любом количестве pods
- **Argo Rollouts**: orchestrator поверх Deployments + Service Mesh, шагает по weights автоматически с health-проверками
- **Flagger**: то же самое, но генерирует Istio/Linkerd конфиг

Без service mesh — ты ограничен **гранулярностью replicas**. Это не плохо, это **архитектурное ограничение**, которое нужно понимать и иногда явно принимать.

## Cleanup

```bash
kubectl delete namespace canary-lab
```

## Учебные observations

- **Один Service может ловить несколько Deployment'ов** через общий subset labels (`app=web` без `track`) — это и есть механика canary в vanilla Kubernetes
- **Доля трафика = доля endpoints**: kube-proxy не знает про "веса", он раскидывает равномерно. Хочешь 10% canary при 9 stable replicas — 1 canary replica
- **kube-proxy probability-based**: при малом N разброс заметный. ~100 запросов могут дать 5–15% canary вместо ожидаемых 10%. Это **не bug**, это статистика
- **Service mesh нужен для precision**: 5/95, 1/99, header-based routing — это уже Istio/Linkerd/Argo, не Kubernetes native
- **`kubectl scale` — мгновенный rollback**: scale canary до 0 → endpoints выпадают за секунды → traffic shift'ится без image rebuild
- **Endpoints lag ~5s**: endpoints controller обновляет Endpoints/EndpointSlice не моментально, плюс kube-proxy sync. Между scale-операцией и реальным shift трафика — секунды задержки. На production это учитывают в health-check timeout'ах
