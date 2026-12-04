# Отчёт по лабораторной работе № 5
## «Развернуть ELK и потрогать Elasticsearch руками»

## Цель работы

Целью лабораторной работы было познакомиться с практическим использованием Elasticsearch для хранения и поиска логов приложения, научиться выполнять запросы и агрегации, настроить автоматическую ротацию индексов с помощью ILM и rollover, а также организовать мониторинг состояния Elasticsearch.

В работе использовалась локальная инфраструктура на Docker Compose. Для работы с логами применялись Elasticsearch и Kibana, а для мониторинга — Elasticsearch Exporter, Prometheus и Grafana.

## Ход выполнения работы

### 1. Развёртывание Elasticsearch и Kibana

На первом этапе я развернул Elasticsearch и Kibana в Docker. После запуска проверил доступность Elasticsearch и состояние кластера с помощью запроса `_cluster/health`. Также открыл Kibana и убедился, что интерфейс доступен.

В ходе работы я разобрался с тем, что состояние кластера Elasticsearch зависит не только от доступности самого узла, но и от назначения шардов и их реплик. В одноузловой конфигурации реплики, которые не могут быть размещены на том же узле, могут привести к состоянию yellow. Для учебной конфигурации с одним узлом количество реплик можно установить равным нулю, если требуется, чтобы все шарды могли быть назначены.

### 2. Подготовка логов, создание индекса и поиск

Поскольку готового приложения, которое генерировало бы логи, не было, я подготовил набор из 30 тестовых JSON-записей. В записях использовались поля `timestamp`, `level`, `service`, `message` и `trace_id`.

Для хранения логов был создан индекс `app-logs` с mapping, в котором типы полей были выбраны с учётом их назначения:

- `timestamp` — дата и время события;
- `level` — уровень логирования;
- `service` — название сервиса;
- `message` — текст сообщения, по которому можно выполнять полнотекстовый поиск;
- `trace_id` — идентификатор трассировки.

После загрузки я проверил количество документов в индексе. Elasticsearch вернул 30 записей, то есть данные были загружены успешно.

Затем я выполнил несколько видов поиска. Сначала проверил полнотекстовый поиск по содержимому поля `message`. После этого выполнил фильтрацию логов по уровню `ERROR` и временному диапазону. Отдельно проверил поиск по конкретному `trace_id`. Это позволило увидеть разницу между поиском по текстовому полю и точной фильтрацией по полям типа `keyword`.

Также была выполнена агрегация, которая подсчитывала количество записей для каждого уровня логирования. Результат получился следующим:

| Уровень | Количество записей |
|---|---:|
| INFO | 15 |
| ERROR | 8 |
| WARN | 7 |
| **Всего** | **30** |

Для просмотра логов в Kibana был создан Data View с шаблоном `app-logs` и временным полем `timestamp`. В разделе Discover я проверил загруженные записи, а затем построил визуализацию распределения логов по уровням.

### 3. Настройка ILM и автоматической ротации индексов

На следующем этапе я настроил ILM — механизм управления жизненным циклом индексов Elasticsearch. Для демонстрации был выбран небольшой порог rollover по количеству документов, чтобы не приходилось генерировать большой объём данных.

Я создал ILM-политику `app-logs-policy`, в которой настроил переход к следующему индексу при достижении порога в 10 документов, а также удаление индекса после заданного срока хранения. Затем создал index template `app-logs-template`, связал его с ILM-политикой и настроил rollover alias `app-logs-write`.

После создания начального индекса `app-logs-000001` запись новых документов выполнялась через alias, а не напрямую в конкретный индекс. Это важно, поскольку приложение может продолжать отправлять данные по одному адресу, а Elasticsearch самостоятельно переключает alias на новый индекс после rollover.

Для демонстрации я добавил документы и проверил список индексов и состояние alias. В результате rollover сработал: появился следующий индекс, а write alias переключился на него. Таким образом, удалось проверить не только создание ILM-политики, но и фактическую работу автоматической ротации.

### 4. Настройка мониторинга в Prometheus и Grafana

Для мониторинга я развернул дополнительные сервисы: Elasticsearch Exporter, Prometheus и Grafana. Exporter получает статистику Elasticsearch и предоставляет её в формате, который может собирать Prometheus. В Prometheus был настроен сбор метрик с exporter, а в Grafana добавлен Prometheus как источник данных.

После подключения я проверил, что Prometheus действительно получает метрики Elasticsearch. В частности, были доступны показатели состояния кластера, использования JVM heap, количества неназначенных шардов и загрузки CPU.

На основе этих метрик я создал в Grafana дашборд с тремя графиками:

1. **JVM Heap Usage** — показывает использование heap-памяти JVM. Эта метрика помогает следить за потреблением памяти Elasticsearch и замечать приближение к пределу.
2. **Unassigned Shards** — показывает количество неназначенных шардов. В нормальном состоянии ожидается нулевое значение. Ненулевое значение может указывать на проблему с размещением шардов или отказоустойчивостью.
3. **Elasticsearch CPU** — показывает загрузку CPU процессом Elasticsearch. Длительная высокая загрузка может привести к увеличению времени обработки запросов.

Отдельно я настроил три правила оповещения:

| Правило | Условие срабатывания | Для чего нужно |
|---|---|---|
| `High JVM Heap Usage` | Использование heap выше 90% в течение 5 минут | Предупреждает о возможной нехватке памяти JVM |
| `Unassigned Shards Detected` | Количество неназначенных шардов больше 0 в течение 5 минут | Помогает обнаружить проблемы с назначением шардов |
| `High Elasticsearch CPU` | Загрузка CPU выше 80% в течение 5 минут | Помогает выявить длительную перегрузку Elasticsearch |

Пороговые значения выбраны для учебной демонстрации. В реальной инфраструктуре их следует подбирать с учётом обычной нагрузки, доступных ресурсов и требований к приложению.

Во время одной из проверок метрик Prometheus показывал состояние `yellow` и один неназначенный шард. Это подтверждает практическую пользу отдельного графика и алерта по `Unassigned Shards`: проблема с назначением шардов становится заметной не только при ручной проверке Elasticsearch, но и через систему мониторинга.

## Впечатления от выполнения работы

Работа оказалась полезной тем, что позволила пройти основные этапы работы с логами и мониторингом последовательно: от запуска Elasticsearch до настройки поиска, ротации индексов и наблюдения за состоянием кластера.

Наиболее интересной для меня частью стала настройка Grafana. Я специально решил попрактиковаться в создании дашбордов **не через код и готовые конфигурационные файлы, а непосредственно через графический интерфейс (UI)**. Мне было важно самостоятельно пройти процесс добавления панелей, выбора источника данных, написания PromQL-запросов, настройки отображения и сохранения дашборда.

Такой способ работы помог лучше понять, из каких частей состоит визуализация: сама метрика ещё не является графиком — необходимо правильно выбрать запрос, определить формат отображения и задать подходящие единицы измерения. Аналогично, при создании алертов пришлось связать метрику с конкретным пороговым условием и временем, в течение которого это условие должно сохраняться.

Также полезным оказался опыт настройки ILM и rollover. Я увидел, что автоматическая ротация позволяет приложению продолжать писать данные через alias, не отслеживая вручную, в какой именно индекс должны попадать новые документы.

В процессе возникали небольшие трудности с окружением Docker, в частности с занятым локальным портом Grafana. Это показало, что при развёртывании нескольких сервисов важно учитывать не только настройки контейнеров, но и доступность портов на хостовой системе.

## Выводы

В ходе лабораторной работы я получил практический опыт развёртывания и настройки инструментов для хранения, поиска и мониторинга логов.

1. Я развернул Elasticsearch и Kibana в Docker и проверил доступность кластера.
2. Создал индекс с mapping для логов, загрузил 30 тестовых записей и выполнил поиск по тексту, фильтрацию по уровню и времени, а также поиск по `trace_id`.
3. Выполнил агрегацию по уровням логирования и построил визуализацию в Kibana.
4. Настроил ILM-политику, index template и rollover alias, после чего убедился, что при достижении заданного порога создаётся новый индекс и alias переключается на него.
5. Подключил Elasticsearch Exporter и Prometheus, проверил поступление метрик и использовал Grafana для их визуализации.
6. Создал дашборд с показателями использования JVM heap, количества неназначенных шардов и загрузки CPU, а также настроил три соответствующих правила оповещения.

Главный результат работы — я не только познакомился с отдельными инструментами, но и собрал из них работающую локальную схему: Elasticsearch хранит логи, Kibana позволяет исследовать их, ILM автоматизирует ротацию индексов, а Prometheus и Grafana обеспечивают наблюдение за состоянием Elasticsearch.

Отдельно я закрепил навыки работы с Grafana через UI. Теперь мне понятнее, как самостоятельно создавать панели мониторинга и правила алертинга, а также как выбирать метрики, которые действительно помогают обнаруживать потенциальные проблемы системы.

## Скриншоты выполненной работы

Все изображения размещены в каталоге `screenshots/` рядом с этим README. Иллюстрации подключены относительными Markdown-ссылками, поэтому они будут отображаться при просмотре README в репозитории или после распаковки архива при условии сохранения структуры каталогов.

### Развёртывание и проверка Elasticsearch

**01 elasticsearch indices**

![01 elasticsearch indices](screenshots/01-elasticsearch-indices.jpg)

**02 elasticsearch ilm explain**

![02 elasticsearch ilm explain](screenshots/02-elasticsearch-ilm-explain.jpg)

**04 elasticsearch cluster info**

![04 elasticsearch cluster info](screenshots/04-elasticsearch-cluster-info.jpg)

### Подготовка логов, поиск и Kibana

**03 kibana data view**

![03 kibana data view](screenshots/03-kibana-data-view.jpg)

**05 index mapping and count**

![05 index mapping and count](screenshots/05-index-mapping-and-count.jpg)

**06 generated json logs**

![06 generated json logs](screenshots/06-generated-json-logs.jpg)

**07 search and filter queries**

![07 search and filter queries](screenshots/07-search-and-filter-queries.jpg)

**08 trace id query**

![08 trace id query](screenshots/08-trace-id-query.jpg)

**09 aggregation by level**

![09 aggregation by level](screenshots/09-aggregation-by-level.jpg)

**10 kibana discover logs**

![10 kibana discover logs](screenshots/10-kibana-discover-logs.jpg)

**11 kibana discover timeline**

![11 kibana discover timeline](screenshots/11-kibana-discover-timeline.jpg)

**12 kibana logs by level visualization**

![12 kibana logs by level visualization](screenshots/12-kibana-logs-by-level-visualization.jpg)

### ILM и rollover

**13 ilm policy setup**

![13 ilm policy setup](screenshots/13-ilm-policy-setup.jpg)

**14 index template setup**

![14 index template setup](screenshots/14-index-template-setup.jpg)

**15 rollover alias setup**

![15 rollover alias setup](screenshots/15-rollover-alias-setup.jpg)

**16 ilm policy details**

![16 ilm policy details](screenshots/16-ilm-policy-details.jpg)

**17 ilm template details**

![17 ilm template details](screenshots/17-ilm-template-details.jpg)

**21 rollover alias check**

![21 rollover alias check](screenshots/21-rollover-alias-check.jpg)

**22 rollover indices check**

![22 rollover indices check](screenshots/22-rollover-indices-check.jpg)

### Мониторинг Prometheus и Grafana

**18 docker compose monitoring services**

![18 docker compose monitoring services](screenshots/18-docker-compose-monitoring-services.jpg)

**19 prometheus configuration**

![19 prometheus configuration](screenshots/19-prometheus-configuration.jpg)

**20 prometheus targets**

![20 prometheus targets](screenshots/20-prometheus-targets.jpg)

**23 prometheus elasticsearch metrics**

![23 prometheus elasticsearch metrics](screenshots/23-prometheus-elasticsearch-metrics.jpg)

**24 grafana monitoring dashboard**

![24 grafana monitoring dashboard](screenshots/24-grafana-monitoring-dashboard.jpg)

### Правила оповещения Grafana

**25 alert high jvm heap**

![25 alert high jvm heap](screenshots/25-alert-high-jvm-heap.jpg)

**26 grafana alert rules list**

![26 grafana alert rules list](screenshots/26-grafana-alert-rules-list.jpg)

**27 alert unassigned shards**

![27 alert unassigned shards](screenshots/27-alert-unassigned-shards.jpg)

**28 alert high cpu**

![28 alert high cpu](screenshots/28-alert-high-cpu.jpg)
