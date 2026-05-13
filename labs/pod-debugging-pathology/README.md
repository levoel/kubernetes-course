# Lab 2 — Pod debugging pathology

Четыре сломанных Pod'а, каждый с разной болезнью. Твоя задача — поставить диагноз, найти улики и предложить fix. **Не открывай `solutions.md`, пока не попробовал сам** — иначе вся ценность lab'ы испаряется.

CKAD-экзамен на 80% состоит из debugging. Эта lab — тренировка main reflex'а: видишь broken pod → знаешь куда смотреть.

## Предусловия

- kind-кластер из `kind-cluster-bootstrap` запущен
- `kubectl` в PATH, контекст `kind-ckad`

## Сценарий

Junior-инженер задеплоил 4 Pod'а в namespace `debug-lab`. Ни один не работает. Тебя вызвали разобраться. У тебя нет описания того, что эти Pod'ы должны делать — только манифесты и behavior кластера.

## Setup

Apply все 4 манифеста:

```bash
kubectl apply -f 01-imagepullbackoff.yaml
kubectl apply -f 02-oomkilled.yaml
kubectl apply -f 03-crashloop.yaml
kubectl apply -f 04-pending-no-resources.yaml
```

Подожди ~2 минуты, чтобы все ошибки "созрели" (image pull backoff не моментален, OOM-loop требует пары рестартов для накопления count'а).

## Первый взгляд

```bash
kubectl get pods -n debug-lab
```

Ожидаемая картина (точные числа RESTARTS будут отличаться):

```
NAME                    READY   STATUS             RESTARTS      AGE
broken-01-imagepull     0/1     ImagePullBackOff   0             2m
broken-02-oom           0/1     OOMKilled          3 (10s ago)   2m
broken-03-crashloop     0/1     CrashLoopBackOff   4 (40s ago)   2m
broken-04-pending       0/1     Pending            0             2m
```

Каждый case — отдельная диагностическая задача.

## Toolbox

Эти команды покрывают 95% debugging-сценариев. Не запоминай — **используй**.

```bash
# Базовые observations
kubectl get pods -n debug-lab -o wide
kubectl get pods -n debug-lab -w           # follow status changes

# Подробности по pod'у — Events, Conditions, Last State
kubectl describe pod <NAME> -n debug-lab

# Логи текущего контейнера
kubectl logs <NAME> -n debug-lab

# Логи ПРЕДЫДУЩЕГО instance (после рестарта) — критично для crash-loop / OOM
kubectl logs <NAME> -n debug-lab --previous

# События namespace, в хронологическом порядке
kubectl get events -n debug-lab --sort-by=.lastTimestamp

# JSON для machine-readable анализа (status.containerStatuses)
kubectl get pod <NAME> -n debug-lab -o yaml | less

# Ephemeral debug container (image не запустился — exec не сработает)
kubectl debug -n debug-lab <NAME> -it --image=busybox:1.36 --target=<container>
```

## Что искать в каждом case

Это **подсказки без spoilers** — указатели куда смотреть, но не ответ.

### Case 01 — `broken-01-imagepull` (`ImagePullBackOff`)

- Глянь `Events` в `kubectl describe`. Что именно kubelet говорит про image?
- Если бы это был приватный registry — какая ошибка была бы вместо?
- Чем отличаются `ErrImagePull` и `ImagePullBackOff`?

### Case 02 — `broken-02-oom` (`OOMKilled`)

- В `kubectl describe` посмотри секцию `Last State` (не `State`). Какой exit code?
- Что значит exit code **137**? Какой signal он кодирует?
- Сравни `resources.limits.memory` в манифесте и **что приложение реально пытается аллоцировать**. Где смотреть последнее?
- `kubectl logs --previous` — что писал процесс перед смертью?
- Это OOM на уровне ноды или на уровне cgroup'ы? Как отличить?

### Case 03 — `broken-03-crashloop` (`CrashLoopBackOff`)

- `kubectl logs` — что говорит приложение?
- Имя статуса вводит в заблуждение: контейнер сейчас **не работает**. Это статус чего тогда?
- Почему `kubectl exec` сюда не зайдёт?
- Что такое exponential backoff в kubelet? Почему между рестартами всё дольше пауза?

### Case 04 — `broken-04-pending`

- Pod в Pending — значит, **scheduler** ещё не выбрал ноду. Где scheduler оставляет следы?
- `kubectl describe pod` — секция `Events`. Что говорит `default-scheduler`?
- Сравни `kubectl describe node` (Allocatable) с `kubectl get pod ... -o yaml` (resources.requests). В чём mismatch?
- В чём разница между `requests` и `limits` для scheduling'а?

## Solutions

Когда диагноз поставлен для **всех четырёх** — открывай [solutions.md](./solutions.md). Там для каждого case:

- Конкретные команды, которые показывают улику
- Точная причина
- Fix (как код, так и pattern)
- Best-practice / observation

## Cleanup

```bash
kubectl delete namespace debug-lab
```

Это снесёт все 4 broken Pod'а одной командой.

## Учебные observations (без spoilers)

- `kubectl describe` **всегда** показывает таймлайн событий в конце — Events объясняют 80% проблем
- `kubectl logs --previous` — must-know флаг для дебага crash'ей. Текущий `kubectl logs` бесполезен, если контейнер только что рестартанул
- `STATUS` в `kubectl get pods` это **итог**, причина почти всегда в `Events` или `containerStatuses[*].lastState`
- `Pending` ≠ "что-то ломается", `Pending` = "scheduler ещё не выбрал ноду" (или не может выбрать никогда)
- Exit code 137 = SIGKILL (128 + 9) = почти всегда OOM. Exit code 143 = SIGTERM = graceful shutdown
- Reading order для unknown'ой проблемы: `get pods` → `describe pod` → `logs (--previous)` → `get events`
