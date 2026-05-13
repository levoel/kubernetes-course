# Хронология Kubernetes и CKAD

## Target курса: Kubernetes v1.35

Курс синхронизирован с **Kubernetes v1.35** — current stable на май 2026 года. Это та же версия, на которой проходит экзамен CKAD (Linux Foundation синхронизирует exam environment с последней минорной версией в течение 4–8 недель после релиза).

Все примеры манифестов проверены на kubectl v1.35 / cluster v1.35 (kind). Различия с предыдущими LTS-подобными версиями (v1.30, v1.31) отмечены явно — для тех, кто работает с managed K8s, где обычно держат N–1 / N–2.

## Major релизы (выборочно)

| Версия | Дата | Что важное для CKAD |
|---|---|---|
| **v1.16** | 2019-09-18 | `apps/v1` стабильно — стандартный API для Deployments |
| **v1.21** | 2021-04-08 | ServiceAccount token projection стал default (BoundServiceAccountTokenVolume) |
| **v1.23** | 2021-12-07 | Dual-stack IPv4/IPv6 GA, ephemeral containers GA (`kubectl debug`) |
| **v1.25** | 2022-08-23 | **Pod Security Admission** GA (заменил PodSecurityPolicy), CronJob GA |
| **v1.26** | 2022-12-09 | **kubelet evicts based on PSI** (Linux), `kubectl events` |
| **v1.27** | 2023-04-11 | **SidecarContainers** alpha (restartPolicy=Always для init), `kubectl explain --output=plaintext-openapiv3` |
| **v1.28** | 2023-08-15 | Sidecar containers beta, native ephemeral container ports |
| **v1.29** | 2023-12-13 | **Sidecar containers beta (default on)**, KMS v2 GA, structured authn config |
| **v1.30** | 2024-04-17 | **Gateway API v1.1** released, ContainerCheckpoint stable, pod affinity matchLabelKeys |
| **v1.31** | 2024-08-13 | NetworkPolicy egress to nodes via selector, AppArmor GA |
| **v1.32** | 2024-12-11 | **Kustomize встроен в kubectl** (всегда был, но stabilized features), DRA (Dynamic Resource Allocation) beta |
| **v1.33** | 2025-04-23 | **Sidecar containers GA**, nftables kube-proxy GA, Gateway API более не optional в CKAD curriculum |
| **v1.34** | 2025-08 | Continued stability improvements |
| **v1.35** | 2025-12 | **Текущая стабильная на 2026, target курса** |

## CKAD curriculum versions

CKAD curriculum привязан к минорной версии Kubernetes. Файл `CKAD_Curriculum_v1.35.pdf` в `github.com/cncf/curriculum` — канонический источник.

| Curriculum | Что нового |
|---|---|
| v1.30 | Helm и Kustomize как packaging tools |
| v1.32 | Kustomize прямо упомянут в Application Deployment |
| v1.33 | Gateway API упомянут наряду с Ingress |
| **v1.35** | Текущий — target курса |

## Домены и веса (v1.35)

| Домен | Вес |
|---|---|
| Application Design and Build | 20% |
| Application Deployment | 20% |
| Application Observability and Maintenance | 15% |
| Application Environment, Configuration and Security | 25% |
| Services and Networking | 20% |

Веса не менялись с major-пересмотра 2021 года; меняется только содержимое подтем под версии API.

## Формат экзамена

- **Длительность**: 2 часа
- **Задач**: 15–20 практических заданий
- **Окружение**: PSI Bridge + PSI Secure Browser (Chromium-based), удалённая VM с `kubectl`, `vim/nano`
- **Проходной балл**: 66%
- **Стоимость**: $445 (на 2026), включена 1 free retake и 2 попытки в killer.sh simulator
- **Срок действия**: 2 года (после 01.04.2024)

### Разрешённые ресурсы во время экзамена

В одной дополнительной вкладке встроенного браузера:
- `kubernetes.io/docs/` (включая локализации `/zh/docs/`, `/ja/docs/`, и т.д.)
- `kubernetes.io/blog/`
- `helm.sh/docs/`
- `github.com/kubernetes/`

**Запрещено**: Stack Overflow, ChatGPT, личные конспекты, сторонние сайты.

## Что НЕ покрываем (вне CKAD scope)

CKAD — developer-focus. Это **не CKA**. Следующее знание не требуется на экзамене и в курсе покрывается только концептуально, без практики:

- **Установка кластера** через kubeadm / kops / managed K8s setup
- **etcd backup и restore** (это CKA / CKS)
- **Сертификат rotation** (kubelet TLS bootstrapping, CA rotation)
- **Upgrade кластера** (kubeadm upgrade)
- **CNI implementation** — установка Calico / Cilium / Weave (что делают — да, как ставить — нет)
- **kube-proxy modes deep dive** — iptables / IPVS / nftables modes (концептуально — да, tuning — нет)
- **Audit logging configuration** на kube-apiserver
- **Custom scheduler plugins** — есть на CKA / CKS

## Глубина курса vs CKAD scope

Курс **шире** CKAD по теории (control plane internals, etcd, controllers, watch streams) — это даёт фундамент, без которого CKAD-задачи решаются механически. Курс **точен** в CKAD scope по практике — мы не учим `kubectl certificate approve`, потому что его на CKAD нет.

Это аналог разницы между «учить вождению по экзаменационным билетам» и «учиться водить». Билеты выучат на 80% — но первая нестандартная ситуация на дороге ставит в тупик.

## Stable, бета и альфа фичи

В курсе явно отмечается зрелость каждой фичи:

- **GA (Generally Available)** — production-ready, можно использовать без оглядки
- **Beta** — включена по умолчанию, API стабилен, но возможны breaking changes
- **Alpha** — выключена по умолчанию, требует `--feature-gates=`, API может меняться

CKAD спрашивает **только GA-фичи** на v1.35. Beta-фичи знать полезно, alpha — нет.

## Ресурсы

- **Curriculum PDF**: https://github.com/cncf/curriculum
- **CKAD page**: https://www.cncf.io/training/certification/ckad/
- **Allowed resources**: https://docs.linuxfoundation.org/tc-docs/certification/certification-resources-allowed
- **killer.sh**: бесплатный simulator (2 попытки включены в exam fee)
- **killercoda.com**: free сценарии (ex-katacoda)
- **dgkanatsios/CKAD-exercises** (GitHub) — community exercise repo
