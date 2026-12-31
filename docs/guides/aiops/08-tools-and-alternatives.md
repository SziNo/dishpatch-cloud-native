# AIOps 08. Every tool used here: what it does, why it was chosen, what else could do it

> After [00-start-here.md](00-start-here.md). For each tool: its job in this template, where it is configured, what
> went wrong with it in the live tests, and the alternatives. The platform's own tools (Karpenter, the Gateway, Argo
> CD itself) are in the platform's guides; here they appear only where the AIOps layer depends on them.

## The three kinds of telemetry, and why all three

| Kind        | What it answers                                     | Example                                      | Collected by → stored in |
| ----------- | --------------------------------------------------- | -------------------------------------------- | ------------------------ |
| **metrics** | how much, how fast, how often, as numbers over time | 20 requests a second, 3 % errors, p95 400 ms | Prometheus               |
| **logs**    | what a process said, line by line                   | "The connection pool has been exhausted"     | Alloy → Loki             |
| **traces**  | the path of one request through the services        | browser → api 1.2 s → payment-provider 1.1 s | Beyla or the SDK → Tempo |

A diagnosis needs all three: metrics say _that_ something changed, traces say _where_ in the chain it starts, logs
say _why_. The analyzer joins them per service (guide 01, "One name per service").

## The tools

### Prometheus and Alertmanager (kube-prometheus-stack, from the platform)

- **Job here:** stores the metrics; evaluates the alert rules every 30 seconds: the platform's general ones per service
  (`AIOpsServiceErrors`, `AIOpsServiceSlow`, `AIOpsContainerOOMKilled`...) and the app's own; **Alertmanager** groups
  the firing alerts by namespace and sends each group to the analyzer's webhook (`terraform/platform/aiops.tf`).
- **Also:** receives the span metrics and the service graph from Tempo (remote write).
- **Alternatives:** Grafana Mimir or Thanos (Prometheus for many clusters and long retention), Amazon Managed Service
  for Prometheus (no servers, paid per sample), VictoriaMetrics (lighter); Grafana's own alerting instead of
  Alertmanager. Prometheus is the default of Kubernetes, and everything else here speaks its query language.

### Grafana (from the platform)

- **Job here:** the UI over all three stores; the **AIOps dashboard** ("AIOps: alerts and diagnoses": the alerts, every
  diagnosis as a row and a mark on the time line) is provisioned by Terraform (`modules/aiops/dashboards`).
- **Alternatives:** Kibana (for Elasticsearch), the AWS console (CloudWatch). Grafana reads every store used here.

### Alloy and Loki (from the platform)

- **Job here:** Alloy runs on every node and sends every container's stdout to Loki with labels (namespace, pod,
  container); Loki stores the lines and the analyzer asks it for the error lines around an alert.
- **Live tests:** a service's logs are labelled with its container name (`api`), its traces with its SDK's name
  (`dishpatch-api`): the analyzer joins the two (guide 01).
- **Alternatives:** Fluent Bit or Vector instead of Alloy; Elasticsearch/OpenSearch or CloudWatch Logs instead of Loki.
  Loki indexes only the labels, not the text, so it is cheap; its query (LogQL) looks like Prometheus'.

### Tempo

- **Job here:** stores the traces (a few hours, `aiops.trace_retention_hours`, on its own gp3 volume) and, with its
  **metrics generator**, turns them into numbers: the request rate, errors and latency per service (span metrics),
  and **who calls whom** (the service graph). The analyzer asks it for the failed and the slow traces of the window.
- **Live tests:** after about 80 minutes of load and incidents it ran out of its 1Gi of memory and was OOMKilled; the
  analyzer got no traces for one incident (and diagnosed Tempo itself correctly). Now `aiops.tempo_memory_limit`, 2Gi.
- **Alternatives:** Jaeger (the classic, needs Elasticsearch or Cassandra for storage), Zipkin, AWS X-Ray (managed,
  its own format), Grafana Cloud or Honeycomb (hosted). Tempo stores traces in plain object or block storage and fits
  next to Loki and Prometheus in Grafana.

### Beyla: traces without changing the application

- **Job here:** a DaemonSet on the app nodes that uses **eBPF** (small programs loaded into the Linux kernel) to see
  every HTTP, gRPC, SQL and Redis call of every process on the node, and makes a span of each, with no line of code
  in the application. It also writes the trace id into the outgoing requests, so one request through several services
  becomes one trace (the service graph needs that). `modules/aiops/beyla.tf`, `values/beyla.yaml`.
- **The price:** it runs privileged and sees the whole node; it knows less than an SDK (no business attributes, no
  inner function calls).
- **Live tests:** during a build, while Karpenter filled fresh nodes with many pods at once, Beyla was OOMKilled
  (limit 512Mi) and the analyzer diagnosed "beyla, memory_leak": right about Beyla, but a platform event, not the
  app's. To watch on the next build; a higher limit is the likely fix.
- **Alternatives:** the **OpenTelemetry SDK** in the application (more detail, needs code: Dishpatch does this), the **OpenTelemetry Operator** (injects the SDK's auto-instrumentation into
  pods, per language), Pixie or Odigos (other eBPF tools), a service mesh (Istio, Linkerd: traces at the proxies).

### The OpenTelemetry SDK (optional, in the application)

- **Job here:** an application that sends its own traces (Dishpatch: every .NET service) gives richer evidence: its own
  span names, the database statements, the queue messages. The platform takes them on the same OTLP address.
- **Alternatives:** Beyla alone (zero code); a vendor's agent (Datadog, New Relic) with its own format.

### Kubernetes events and Argo CD: what changed

- **Job here:** the analyzer reads the Kubernetes events of the window (a pod killed for memory, a probe failing, a
  back-off, a node not ready) and what runs where (the image versions, the ReplicaSets); Argo CD's history says what
  was deployed and when. A deploy just before the first alert is the most common cause of incidents.
- **Live tests:** a pod's events name the pod (`api-5b9df44565-bmvqp`); they must be tied to the service, or a memory
  leak looks like a platform problem (it did, until the fourth tuning).
- **Alternatives:** an event exporter into Loki, the cluster's audit log, a CI/CD tool's deploy markers.

### Amazon Bedrock and Amazon Nova Lite: the model

- **Job here:** the one model call per incident (`internal/llm/bedrock.go`, the Converse API, temperature 0, a token
  cap), through the EU inference profile `eu.amazon.nova-lite-v1:0`, so the data stays in EU regions. The analyzer's
  role may call only that model (Pod Identity, `modules/aiops/analyzer.tf`).
- **Why Nova Lite:** cheap (a diagnosis costs about a hundredth of a cent), fast, available on a learning account,
  good enough when the rules have done the ranking. Measured: on fifteen incidents it agrees with the tuned rules.
- **Alternatives:** any other Bedrock model (Claude, Llama, Mistral: change `aiops.bedrock_model_id`), or a model
  outside AWS (OpenAI, a local one with Ollama) by writing one more `llm.Model`: guide 02, "Another model".

### The analyzer's own parts

| Part                 | What it is                                                                          | Alternatives                                                             |
| -------------------- | ----------------------------------------------------------------------------------- | ------------------------------------------------------------------------ |
| the rules            | points per signal per service (guide 01): explainable, free, deterministic          | a statistical model learned from many incidents (needs hundreds of them) |
| redaction and fences | secrets, e-mail and IP addresses removed; every piece of evidence in a fenced block | sending the raw logs (never), a separate PII detection service           |
| recordings           | every live incident saved as a snapshot, downloaded with `aiops-snapshot.sh`        | none built in to other tools: this is what makes the tuning measurable   |
| replay and score     | the same code run on recordings, the answer scored against the known cause          | judging diagnoses by hand (slow, not repeatable)                         |
| the lookback, 10 min | the window before the first alert (`aiops.analyzer_lookback`)                       | longer finds slow causes but mixes incidents (30 minutes did, guide 05)  |

## What it would take to run this for real

The template is complete for learning and measuring; for a team on call, three things are missing (guide 00, "What
happens when something breaks"): **notifications** (Alertmanager to e-mail, Slack or SNS, and the diagnosis in the same
message), **memory metrics per container in the evidence** (the one incident the tuning could not fix needed them),
and more incidents to tune on than fifteen.
