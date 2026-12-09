# Лабораторная работа №6 — внутренний GitLab

Проект разворачивает внутреннюю платформу разработки: GitLab CE, Keycloak SSO, внешний nginx с TLS и ограничениями доступа, GitLab Runner (Docker executor), Kubernetes Runner (эфемерные job-поды), Prometheus и Grafana. В качестве объекта CI/CD используется небольшой Python HTTP-сервис.

> **Важно.** Это учебный стенд, не production-конфигурация. Не публикуй его в интернет с демонстрационными паролями. Для полноценной проверки нужны Docker с запасом RAM (GitLab желательно выделить 4–6 ГБ), доступный Kubernetes-кластер для dynamic runner и скриншоты фактического запуска. Скриншоты намеренно не подделаны и должны быть сделаны после запуска у тебя.

## 1. Состав проекта

```text
.
├── service/                         # demo-сервис, Dockerfile, unit-тесты
├── .gitlab-ci.yml                   # lint/test/build/publish/deploy stages
└── infra/
    ├── docker-compose.yml           # основной стенд
    ├── .env.example                 # шаблон переменных
    ├── generate-certs.sh            # локальный CA + SAN сертификат
    ├── gitlab/                      # GitLab Omnibus config (в compose)
    ├── keycloak/realm-export.json   # realm team + OIDC clients + test user
    ├── nginx/nginx.conf             # reverse proxy, TLS, ACL, rate limit
    ├── runners/                     # static runner registration + K8s values
    ├── prometheus/                  # scrape config + alert rules
    └── grafana/provisioning/        # datasource + dashboard
```

## 2. Требования и подготовка

- Docker Engine + Docker Compose plugin;
- не менее 8 ГБ свободной RAM на машине (GitLab сам по себе требует около 4 ГБ);
- `openssl` для сертификата;
- для dynamic runner дополнительно Kubernetes-кластер, `kubectl` и Helm 3;
- свободные порты TCP 80 и 443.

Перейди в каталог `infra` и создай конфигурацию:

```bash
cd infra
cp .env.example .env
```

Измени все пароли в `.env`. Значения `GITLAB_OIDC_CLIENT_SECRET` и `GRAFANA_OIDC_CLIENT_SECRET` должны совпадать со значениями `secret` соответствующих клиентов в `keycloak/realm-export.json`. Измени пароль пользователя `student` в realm export до первого старта. `TRUSTED_NETWORK` укажи как CIDR своей доверенной LAN, а `RUNNER_NETWORK` — CIDR Docker bridge для static runner, `K8S_RUNNER_NETWORK` — CIDR Kubernetes pod/node subnet для dynamic runner. Registry доступен только из доверенной LAN и этих runner-сетей. Не используй `0.0.0.0/0`.

Сгенерируй сертификат:

```bash
chmod +x generate-certs.sh
./generate-certs.sh
```

Скрипт создаёт локальный CA и сертификат с SAN для `gitlab.example.local`, `registry.example.local`, `grafana.example.local`, `keycloak.example.local`. Установи `infra/nginx/certs/lab6-ca.crt` в доверенные корневые сертификаты ОС/браузера, иначе браузер покажет предупреждение о самоподписанном сертификате.

Добавь в hosts-файл компьютера (Windows: `C:\Windows\System32\drivers\etc\hosts`, Linux/macOS: `/etc/hosts`) строки:

```text
127.0.0.1 gitlab.example.local registry.example.local grafana.example.local keycloak.example.local
```

Если стенд работает на другом компьютере/сервере, вместо `127.0.0.1` укажи его LAN IP. В этом случае `TRUSTED_NETWORK` также должен соответствовать сети клиента.

## 3. Запуск инфраструктуры

```bash
docker compose up -d
```

Первый запуск GitLab может занимать 5–10 минут. Проверяй состояние:

```bash
docker compose ps
docker compose logs -f gitlab
```

Открой:

- GitLab: <https://gitlab.example.local>
- Keycloak: <https://keycloak.example.local>
- Grafana: <https://grafana.example.local>
- Prometheus (внутри Docker-сети): `http://prometheus:9090`

Пароль root GitLab задаётся через `GITLAB_ROOT_PASSWORD`; пароль администратора Grafana — через `GRAFANA_ADMIN_PASSWORD`. Учетные данные тестового SSO-пользователя — `student` и пароль, заданный тобой в realm export.

### 3.1. Keycloak: realm, clients и SSO

Realm `team` — отдельное пространство пользователей, ролей и настроек безопасности. В нём импортируются два confidential OIDC-клиента:

- `gitlab`: redirect URI `https://gitlab.example.local/users/auth/openid_connect/callback`;
- `grafana`: redirect URI `https://grafana.example.local/login/generic_oauth`.

GitLab и Grafana знают issuer realm и client ID/secret. При входе пользователь открывает приложение, оно перенаправляет браузер на Keycloak, Keycloak проверяет логин/пароль и возвращает authorization code на зарегистрированный callback. Приложение обменивает code на токены по back-channel, проверяет их и создаёт собственную сессию. Пароль пользователя передаётся только Keycloak.

В GitLab на странице входа выбери **Keycloak**. В Grafana — **Sign in with Keycloak**. В обоих случаях используй одного пользователя `student`. Локальные root/admin аккаунты оставлены для аварийного администрирования стенда, но не являются проверкой SSO.

### 3.2. Nginx — внешний рубеж

Внешний nginx — единственная точка публикации веб-сервисов на хосте. Он выполняет TLS termination, перенаправляет HTTP на HTTPS и передаёт запросы внутренним контейнерам.

Правила:

1. `/admin` GitLab разрешён только из `TRUSTED_NETWORK`, остальным возвращается `403`.
2. Container Registry (`registry.example.local`) разрешён только из `TRUSTED_NETWORK` и внутренних сетей CI runner (`RUNNER_NETWORK` и `K8S_RUNNER_NETWORK`), чтобы pipeline мог публиковать образы; извне обеих сетей доступ закрыт.
3. `/users/sign_in` ограничен `5r/m` с `burst=3`; превышение возвращает `429`.

Админская зона и Registry содержат чувствительные операции/артефакты. Ограничение сети уменьшает поверхность атаки, а rate limit затрудняет массовый перебор паролей. Для реальной эксплуатации дополнительно нужны VPN, централизованный аудит, fail2ban/WAF и корректная настройка real IP за балансировщиком.

Проверка:

```bash
curl -k -I https://gitlab.example.local/
curl -k -I https://gitlab.example.local/admin
```

Для проверки `403` выполняй запрос с IP вне доверенной сети. Для `429` отправь серию запросов к `/users/sign_in` быстрее заданного лимита. Если тестируешь с доверенного IP, временно сузь `TRUSTED_NETWORK` до другой тестовой подсети и перезагрузи nginx:

```bash
docker compose restart nginx
```

### 3.3. Static runner (Docker executor)

Создай в GitLab project/group runner с тегом `static`, отключи `Run untagged jobs`, скопируй authentication token вида `glrt-...` в `STATIC_RUNNER_TOKEN` файла `infra/.env`, затем перезапусти runner:

```bash
docker compose up -d gitlab-runner-static
docker compose logs -f gitlab-runner-static
```

Runner регистрируется скриптом `infra/runners/register-static.sh`, использует Docker executor и остаётся запущенным. Он назначен для короткого lint и deploy-шага: быстрый старт важнее дополнительной изоляции отдельного pod на каждую короткую задачу. Окружение runner постоянно, поэтому не следует хранить в нём рабочие секреты или доверять непроверенным проектам.

### 3.4. Dynamic runner (Kubernetes executor)

Dynamic runner использует Kubernetes executor. Менеджер runner остаётся установленным в кластере, но каждый CI job создаётся отдельным временным pod и удаляется после завершения. Подготовь кластер (например, kind/minikube или учебный кластер команды), настрой `kubectl` context и убедись, что Kubernetes-ноды могут разрешить и достичь `gitlab.example.local` по HTTPS. Для локального стенда setup-скрипт создаёт Kubernetes Secret с CA сертификатом; Kubernetes-ноды всё равно должны иметь сетевой маршрут и DNS-запись к `gitlab.example.local`.

Создай в GitLab второй runner с тегом `dynamic`, отключи untagged jobs и экспортируй token:

```bash
export DYNAMIC_RUNNER_TOKEN='glrt-...'
export GITLAB_URL='https://gitlab.example.local/'
chmod +x runners/setup-dynamic-runner.sh
./runners/setup-dynamic-runner.sh
```

Скрипт устанавливает GitLab Runner Helm chart в namespace `gitlab-runner`. Параметры Kubernetes executor находятся в `infra/runners/dynamic-values.yaml`. Проверка временных pod:

```bash
kubectl get pods -n gitlab-runner -w
kubectl get pods -A -w
```

Задачи `unit_tests` и `build_image` помечены тегом `dynamic`: тесты можно распараллелить, а сборка получает отдельное чистое окружение. При параллельном запуске нескольких pipeline наблюдай создание нескольких job-pod и их удаление после завершения.

### 3.5. Почему задачи распределены так

| Задача | Runner | Причина |
|---|---|---|
| `lint` | static | Быстрый короткий шаг; невыгодно ждать создание pod |
| `unit_tests` | dynamic | Изоляция и параллельный запуск двух экземпляров |
| `build_image` | dynamic | Чистое окружение и возможность масштабировать сборки |
| `deploy_demo` | static | Короткий шаг; в реальном deploy runner должен быть защищённым и иметь ограниченный доступ к окружению |

Гипотеза: static выгоден при стабильной небольшой нагрузке и коротких задачах, поскольку не тратится время на создание worker; недостаток — ресурсы простаивают и окружение сохраняется между задачами. Dynamic выгоден при пиках параллельной нагрузки: worker создаются по требованию и дают изоляцию, но старт занимает время и кластер должен иметь запас ресурсов. Фактический вывод о нагрузке заполни после запуска нескольких pipeline — он зависит от мощности локальной машины и Kubernetes.

### 3.6. CI/CD

`.gitlab-ci.yml` содержит этапы:

- `lint` — проверка синтаксиса Python на static runner;
- `unit_tests` — два параллельных задания на dynamic runner;
- `build_image` — Docker build и push в GitLab Container Registry на dynamic runner;
- `deploy_demo` — демонстрационный шаг на static runner.

Для Registry и GitLab token endpoint в лабораторном стенде используется self-signed TLS; Docker-in-Docker получает параметры `--insecure-registry` для `registry.example.local` и `gitlab.example.local`. Не переноси этот обход проверки сертификата в production: там используй сертификат от доверенного CA.

Чтобы pipeline запускался, подключи оба runner к проекту, запушь `.gitlab-ci.yml` и сервис в GitLab, а для публикации образа включи Container Registry в настройках проекта. Сборка публикует `$CI_REGISTRY_IMAGE:$CI_COMMIT_SHORT_SHA` и `latest` для default branch.

## 4. Мониторинг GitLab

Выбран GitLab: его встроенный Prometheus endpoint включён Omnibus-конфигурацией и доступен внутри Docker-сети как `http://gitlab:80/-/metrics`. Prometheus собирает метрики каждые 15 секунд с GitLab endpoint `/-/metrics` (доступ для Docker-подсети `172.30.0.0/24` разрешён через `monitoring_whitelist`). Grafana автоматически получает datasource Prometheus и dashboard **GitLab — operational overview**.

На dashboard выведены:

- число HTTP-запросов в секунду с разбивкой по HTTP status;
- P95 времени ответа;
- P95 времени ожидания задания в очереди Sidekiq;
- скорость ответов 5xx.

Три выбранных сигнала для алертов:

1. **GitLabHigh5xxRate** — доля 5xx выше 5% в течение 5 минут. Сигнализирует о сбоях GitLab, БД или зависимостей; угрожает доступности интерфейса и API.
2. **GitLabHighP95Latency** — P95 выше 2 секунд в течение 10 минут. Показывает деградацию производительности; пользователи и CI jobs могут сталкиваться с задержками и таймаутами.
3. **GitLabSidekiqQueueBacklog** — P95 ожидания задания в очереди Sidekiq выше 60 секунд в течение 10 минут. Указывает на отставание фоновых задач; могут задерживаться уведомления, обработка pipeline и другие фоновые операции.

Правила загружены в Prometheus (`infra/prometheus/alerts.yml`). Для отправки уведомлений в реальный канал потребуется настроить Alertmanager receiver; в этом стенде проверяется вычисление правил и их отображение в Prometheus.

## 5. Проверка и диагностика

```bash
# Состояние контейнеров
docker compose ps

# Логи отдельных сервисов
docker compose logs -f gitlab nginx keycloak grafana prometheus

# Проверка сервиса локально (после docker build/run или из pipeline)
cd ../service
python -m unittest -v

# Prometheus targets и alerts
# Открой Prometheus UI через port-forward/временную публикацию порта либо выполни:
docker compose exec prometheus promtool check rules /etc/prometheus/alerts.yml

# Kubernetes dynamic jobs
kubectl get pods -n gitlab-runner -w
```

Если GitLab не стартует, сначала проверь доступную RAM и `docker compose logs gitlab`. Если OIDC discovery не проходит, проверь hosts/DNS, доступность `https://keycloak.example.local/realms/team/.well-known/openid-configuration` из контейнера GitLab/Grafana и совпадение client secret/redirect URI. Если Grafana показывает `No data`, проверь `Prometheus -> Status -> Targets` и наличие метрик GitLab на `http://gitlab:80/-/metrics` из Docker-сети.

## 6. Ручные действия и что приложить к сдаче

Автоматизированы compose-сервисы, импорт realm, конфигурация nginx, provisioning Grafana/Prometheus, регистрация static runner и установка dynamic runner через Helm script. Ручными остаются действия, которые требуют пользовательских credentials или локальной инфраструктуры:

1. создать `.env`, поменять пароли и сгенерировать сертификат;
2. добавить домены в hosts и доверить локальный CA;
3. создать два runner в GitLab UI и передать их `glrt-` токены в конфигурацию;
4. подготовить Kubernetes cluster и выполнить setup script;
5. запустить несколько pipeline и снять реальные скриншоты.

Скриншоты, которые нужно добавить в отчёт после запуска:

- Keycloak login при входе в GitLab;
- Keycloak login при входе в Grafana;
- `403` для `/admin` с IP вне доверенной сети;
- `429` при превышении rate limit;
- pipeline с заданиями static и dynamic;
- временные Kubernetes job-pod во время параллельной нагрузки;
- Grafana dashboard с поступающими метриками.

Не добавляй фиктивные скриншоты: это должны быть результаты реального запуска на твоей машине.

## 7. Остановка и удаление данных

```bash
cd infra
docker compose down
```

Чтобы удалить также volumes (GitLab data, Grafana и т.д.; операция необратима):

```bash
docker compose down -v
```
