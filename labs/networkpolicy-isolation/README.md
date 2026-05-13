# Lab 3 — NetworkPolicy isolation

Three-tier app (frontend / backend / database) с поэтапной микросегментацией через NetworkPolicies. На каждом шаге проверяем, что разрешено и что заблокировано — наглядно через `kubectl exec` + `curl`/`nc`/`psql`.

Эта lab учит **главному counter-intuitive поведению** NetworkPolicy:

> Apply default-deny egress, забудь allow DNS → даже разрешённый ingress traffic не пройдёт, потому что приложение не может зарезолвить service-имя.

Этот pitfall — топ-1 причина "почему мои policies не работают" в production.

## Предусловия

- kind-кластер из `kind-cluster-bootstrap` запущен **с Cilium** (или другим CNI с NetworkPolicy support)
- Без правильного CNI policies просто игнорируются — никакой ошибки, traffic как будто без них

Проверка, что CNI enforce'ит:

```bash
kubectl get pods -n kube-system | grep -E "cilium|calico"
```

Если ничего — вернись к Lab 1.

## Топология

```
namespace frontend     namespace backend     namespace database
+----------------+     +----------------+     +----------------+
| frontend       |     | backend        |     | database       |
| (nginx+netshoot)|--->| (nginx+netshoot)|--->| (postgres)     |
| Service :80    | ?   | Service :80    | ?   | Service :5432  |
+----------------+     +----------------+     +----------------+
```

Цель — реализовать только указанные стрелки. Всё остальное должно быть заблокировано (frontend → database, database → backend, etc.).

## Шаг 0 — namespaces и deployments

```bash
kubectl apply -f 00-namespaces.yaml
kubectl apply -f 01-deployments.yaml

kubectl get pods -A | grep -E "frontend|backend|database"
# подожди, пока все 3 deployment'а в Ready (~30s)
```

В каждом app-pod'е есть второй контейнер `tools` (`nicolaka/netshoot`) — там есть `curl`, `nc`, `dig`, `psql`. Все network-тесты будем гонять через него.

## Шаг 1 — baseline (без policies всё открыто)

Сохрани имена pod'ов в переменные — пригодится:

```bash
FE=$(kubectl get pod -n frontend -l app=frontend -o jsonpath='{.items[0].metadata.name}')
BE=$(kubectl get pod -n backend -l app=backend -o jsonpath='{.items[0].metadata.name}')
DB=$(kubectl get pod -n database -l app=database -o jsonpath='{.items[0].metadata.name}')

echo "FE=$FE  BE=$BE  DB=$DB"
```

Проверяем, что без policies всё работает (флэт-сеть Kubernetes):

```bash
# frontend → backend HTTP
kubectl exec -n frontend "$FE" -c tools -- curl -sS -o /dev/null -w "%{http_code}\n" \
  http://backend.backend.svc.cluster.local:80
# 200

# backend → database TCP (порт открыт)
kubectl exec -n backend "$BE" -c tools -- nc -zv database.database.svc.cluster.local 5432
# database.database.svc.cluster.local (10.96.x.x:5432) open

# frontend → database (тоже работает, это потенциальная дыра!)
kubectl exec -n frontend "$FE" -c tools -- nc -zv database.database.svc.cluster.local 5432
# open

# database → backend (тоже работает — нелогично, но без policy всё разрешено)
kubectl exec -n database "$DB" -c tools -- nc -zv backend.backend.svc.cluster.local 80 2>&1 || true
```

**Observation**: дефолтная Kubernetes-сеть — это **flat L3**. Любой pod может достучаться до любого другого, если знает IP/имя. NetworkPolicy — единственный способ это ограничить.

## Шаг 2 — default-deny на backend и database

```bash
kubectl apply -f 02-deny-all.yaml
```

Теперь backend и database полностью изолированы — ни ingress, ни egress.

```bash
# Это ВСЕ должны fail (timeout, не "refused")
kubectl exec -n frontend "$FE" -c tools -- curl --max-time 3 -sS -o /dev/null -w "%{http_code}\n" \
  http://backend.backend:80 || echo "blocked (ok)"

kubectl exec -n backend "$BE" -c tools -- nc -w 3 -zv database.database 5432 || echo "blocked (ok)"
```

**Observation**: NetworkPolicy блокирует **трафик с белым списком** — нет правил → нет дырок. policyTypes `Ingress` + `Egress` без секций `ingress:` / `egress:` = всё запрещено.

### Pitfall #1 — внутри-namespace связь тоже умирает

Если ты добавишь deny-all также в **frontend** и сделаешь два pod'а внутри frontend'а — они не достучатся друг до друга. Default-deny не делает скидок на namespace.

## Шаг 3 — точечные allow rules

```bash
kubectl apply -f 03-allow-frontend-to-backend.yaml
kubectl apply -f 04-allow-backend-to-db.yaml
```

Что ожидаем (наивная модель):

- frontend → backend:80 — должно работать
- backend → database:5432 — должно работать

Проверяем:

```bash
# frontend → backend
kubectl exec -n frontend "$FE" -c tools -- curl --max-time 5 -sS -o /dev/null -w "%{http_code}\n" \
  http://backend.backend:80
# ??? скорее всего БУДЕТ работать, потому что у frontend НЕТ deny-all egress

# backend → database
kubectl exec -n backend "$BE" -c tools -- nc -w 5 -zv database.database 5432
# ??? ПОСМОТРИ внимательно. Скорее всего: name or service not known.
```

**Surprise**: backend → database не работает не потому что TCP блокируется (egress разрешён в `04-allow-backend-to-db.yaml`), а потому что **DNS не работает**. Backend под deny-all egress → запрос к kube-dns тоже блокируется → resolve фейлится → `nc` падает на `Could not resolve hostname`.

### Pitfall #2 (killer) — DNS под default-deny egress

Дебаг:

```bash
kubectl exec -n backend "$BE" -c tools -- dig +time=2 +tries=1 database.database.svc.cluster.local
# ;; connection timed out; no servers could be reached
```

DNS-резолв в Kubernetes идёт через **kube-dns Service** в namespace `kube-system` на UDP/TCP порт 53. Default deny egress в backend → kube-dns тоже под запретом → имя не резолвится → даже **корректно разрешённый** TCP-egress на database никогда не используется, потому что приложение не знает IP.

## Шаг 4 — allow DNS

```bash
kubectl apply -f 05-allow-dns.yaml
```

Теперь:

```bash
kubectl exec -n backend "$BE" -c tools -- dig +short database.database.svc.cluster.local
# 10.96.x.x

kubectl exec -n backend "$BE" -c tools -- nc -w 5 -zv database.database 5432
# open ✓

# Real psql проверка:
kubectl exec -n backend "$BE" -c tools -- \
  bash -c 'PGPASSWORD=labpass psql -h database.database -U postgres -d lab -c "SELECT 1;"'
# (1 row)
```

И negative tests (всё ещё должны быть blocked):

```bash
# frontend → database (database всё ещё под deny-all, без allow от frontend)
kubectl exec -n frontend "$FE" -c tools -- nc -w 3 -zv database.database 5432 || echo "blocked (ok)"

# database egress наружу (даже DNS-резолв в kube-dns у нас разрешён, но другие endpoints нет)
kubectl exec -n database "$DB" -c tools -- nc -w 3 -zv backend.backend 80 || echo "blocked (ok)"
```

## Шаг 5 — итоговая матрица

```
                       frontend → backend → database
                          :80       :5432       (return path сам по себе работает,
                                                policies are stateful)

Direct frontend → database :5432  → BLOCKED  ✓
Database → backend / outward       → BLOCKED  ✓
Anyone → kube-dns :53              → ALLOWED  ✓
```

Этого минимума достаточно, чтобы три-tier app работала и при этом БД была изолирована от прямого доступа из frontend'а.

## Cleanup

```bash
kubectl delete ns frontend backend database
```

## Учебные observations

- **NetworkPolicy = whitelist**. Default — allow all. Как только ты применяешь хотя бы одну policy с указанным `policyType: Ingress` (или `Egress`), к выбранным pod'ам применяется implicit deny для этого направления. Дальше открываешь нужные дырки.
- **DNS — это egress**. Все service-имена резолвятся через kube-dns в kube-system. Default-deny egress без allow-DNS = приложение слепое. Это **самый частый bug** в NP debugging.
- **policyTypes обязателен** для egress. Если у тебя есть только `ingress:` секция, то egress остаётся не-policed (allow all). Если есть только `egress:` — ingress allow all. Если хочешь default-deny — указывай оба policyType явно, даже без секций.
- **Policies stateful**. Если разрешил backend → database SYN, то reply ACK от database обратно тоже разрешён автоматически. Не надо отдельной reverse policy.
- **podSelector + namespaceSelector — это AND**. Если в `from` указано и то, и другое в одном элементе списка `from:` — пускаются только pods, удовлетворяющие **обоим** условиям. Хочешь OR — разные элементы списка.
- **CNI должен реально enforce'ить policy**. kindnet (default kind CNI) и flannel — **не enforce'ят** NetworkPolicy. Cilium, Calico, Antrea, Weave — enforce'ят. Если policies не работают совсем — проверь, какой CNI установлен.
