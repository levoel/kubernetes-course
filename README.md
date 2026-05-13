# Kubernetes Ultimate — CKAD Course

Глубокий курс по Kubernetes, полностью покрывающий программу сертификации **Certified Kubernetes Application Developer (CKAD v1.35)**.

Это не очередной «20 команд kubectl за час». Курс отвечает на вопросы вида «что именно происходит в кластере между моментом `kubectl apply -f deploy.yaml` и моментом, когда первый Pod становится Ready». Каждый раздел — от reconcile loops в controllers до iptables-правил за Service ClusterIP — препарирован до уровня, на котором становится понятно, **почему** API ведёт себя именно так.

## Целевая аудитория

- Инженеры, которые сдают **CKAD** и хотят сдать с первого раза, понимая суть, а не зазубривая команды.
- Разработчики backend / data, чьи приложения деплоятся в Kubernetes и которые устали от «приложение упало в проде» без понимания почему.
- Platform engineers, проектирующие deployment-паттерны для команд.

## Что внутри

**21 модуль** (~70 часов), синхронизирован с **Kubernetes v1.35** (текущая стабильная на май 2026):

| # | Модуль | Что препарируем |
|---|---|---|
| 00 | Введение | О курсе, навигация |
| 01 | Landscape & CKAD | Почему Kubernetes, история, CNCF, что такое CKAD, формат экзамена |
| 02 | **Архитектура** ★ | kube-apiserver, etcd, scheduler, controllers, kubelet, kube-proxy — что делает каждый |
| 03 | kubectl & API | imperative vs declarative, REST API, `--dry-run`, watch streams, kubeconfig |
| 04 | Pods & Images | Pod lifecycle, restartPolicy, Dockerfile, multi-stage, registries, imagePullPolicy |
| 05 | Workload Resources | Deployment, ReplicaSet, DaemonSet, Job, CronJob, StatefulSet |
| 06 | ConfigMaps & Secrets | env, envFrom, volume, subPath, типы Secrets, etcd encryption at rest |
| 07 | Storage | emptyDir, hostPath, PV/PVC, StorageClass, dynamic provisioning, access modes |
| 08 | **Services & Networking** ★ | ClusterIP, NodePort, LoadBalancer, headless, EndpointSlices, DNS, kube-proxy modes |
| 09 | Ingress & Gateway API | Ingress controllers, host/path routing, TLS, Gateway API (HTTPRoute, Gateway) |
| 10 | **NetworkPolicies** ★ | ingress/egress, podSelector, namespaceSelector, deny-all patterns, CNI gotchas |
| 11 | Multi-container Patterns | sidecar, init, ambassador, adapter — когда что |
| 12 | Probes | liveness/readiness/startup, exec/httpGet/tcpSocket/grpc, timing tuning |
| 13 | Resources & QoS | requests/limits, Guaranteed/Burstable/BestEffort, LimitRange, ResourceQuota, OOMKilled |
| 14 | **Security** ★ | SecurityContext, ServiceAccount, RBAC, Pod Security Standards |
| 15 | Observability & Debug | logs, events, kubectl describe/debug, ephemeral containers, port-forward |
| 16 | Deployment Strategies | RollingUpdate, Recreate, blue-green, canary, rollback |
| 17 | Helm & Kustomize | install/upgrade/rollback, Charts, Kustomize overlays |
| 18 | CRDs, Operators, Admission | CRD концепция, Operator pattern, admission webhooks |
| 19 | Production Patterns | 12-factor on K8s, secret rotation, observability stack, GitOps |
| 20 | **CKAD Exam Prep** ★ | Формат, allowed resources, time management, kubectl aliases, killer.sh |

★ = killer differentiator — место, где курс уходит глубже типичных CKAD-материалов.

## Технологии

- **Kubernetes v1.35** (current stable, May 2026) — соответствует версии экзамена
- **kubectl v1.35**
- **Helm v3.16+**, **Kustomize** (встроен в kubectl)
- **kind / minikube** для labs
- **Docker** / **containerd** как container runtime
- **Linux** — все labs запускаются под Linux (macOS через Docker Desktop / OrbStack тоже)

## Почему именно CKAD

CKAD — самая прикладная из трёх Kubernetes-сертификаций CNCF (CKA, CKAD, CKS). Это developer-focus: вы не настраиваете kubeadm, не делаете etcd backup, не ротируете сертификаты. Вы пишете манифесты, отлаживаете Pod-ы, проектируете workload-паттерны для приложения. Это ровно тот kubectl, которым ежедневно пользуется backend / platform engineer.

Курс не упрощён до набора шорткатов «как сдать экзамен». Каждая команда поставлена в архитектурный контекст: вы видите `kubectl get pods` и понимаете, что произошёл watch-запрос к kube-apiserver, который сходил в etcd. Это то, что отличает инженера от «kubectl-юзера».

## Структура репозитория

```
kubernetes-course/
├── config.json
├── README.md
├── VERSIONS.md
├── data/
│   ├── glossary.json
│   └── troubleshooting.json
├── src/
│   ├── components/diagrams/    # Курс-специфичные React-визуализации
│   └── content/
│       ├── course/             # MDX уроки (модуль/урок)
│       └── quizzes/            # JSON квизы (per-lesson + _exam.json)
└── labs/                       # Docker / kind-based hands-on labs
    ├── kind-cluster-bootstrap/
    ├── pod-debugging-pathology/
    ├── networkpolicy-isolation/
    └── canary-deploy-with-services/
```

## Lab-философия

Labs — это **не упражнения «повтори за мной»**. Каждая лаба показывает **пограничный кейс**: что происходит при race condition между двумя Deployments на одном Service selector, как ведёт себя NetworkPolicy на CNI без поддержки egress, что показывает `kubectl debug --image=busybox` когда контейнер ушёл в CrashLoopBackOff.

## Глубина

CKAD требует **прикладного** знания — но без понимания внутренностей вы упрётесь в потолок на первом же production-инциденте. Этот курс копает до уровня:

- Какие именно Kubernetes API-объекты создаются при `kubectl run nginx`.
- Что такое watch-stream через etcd-revision и зачем нужны EndpointSlices вместо Endpoints.
- Почему `kubectl exec` работает через SPDY/WebSocket upgrade на API server.
- Как ServiceAccount JWT-токен попадает в Pod (token projection vs legacy mount).
- Что именно делает `iptables -t nat` в kube-proxy iptables-mode и почему это deprecated в пользу IPVS / nftables.

## Автор

Lev Neganov — neganovlevs@gmail.com

## Лицензия

MIT
