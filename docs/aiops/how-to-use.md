# How to use the AIOps platform

Two things a project can do with it, and they are independent:

| You want to                                                | What your application has to give                         | Needed?  |
| ---------------------------------------------------------- | --------------------------------------------------------- | -------- |
| **have its incidents analyzed** (the analyzer works on it) | almost nothing: be deployed as a folder under `k8s/apps/` | yes      |
| **measure how well it is analyzed** (a quality check)      | incidents with known causes, in the platform's files      | optional |

> **Status:** the analyzer's offline part works today (phases P2-P3: `replay` and `score`, with the rules or the
> model). The telemetry is in the platform (P4a: traces with no change in the app, the metrics made from them, the
> general alerts), and so is the live analysis (P4b-P5a: every Alertmanager notification becomes a diagnosis, from
> the metrics, logs, traces and changes around it), each one recorded as a snapshot and shown on the AIOps dashboard
> (P5b); the fault scenarios record incidents with a known cause (P6). All of it was tried on a live cluster once
> (P7, [the checklist](live-test.md)); the measurement and the tuning come with a real project.

## 1. Have its incidents analyzed

**The rule of the platform: the application gives as little as possible, the platform does as much as it can.**

### What the platform does for every application, with no code in it

| What                                          | How the platform gets it                                                                                                                                      |
| --------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **logs**                                      | Alloy collects every pod's stdout into Loki; JSON is read field by field, other formats (logfmt, common patterns) as well as it can _(the field reading: P5)_ |
| **traces**                                    | Grafana Beyla, eBPF on every app node: the HTTP, gRPC, SQL, Redis, Kafka calls of every process, any language, linked into one trace per request _(P4a)_      |
| **request rate, errors, latency per service** | Tempo's metrics-generator, from the traces: no `/metrics` needed for these _(P4a)_                                                                            |
| **who calls whom**                            | Tempo's service graph, from the traces _(P4a)_                                                                                                                |
| **general alerts**                            | the platform's own rules on the above: more than 5 % of a service's requests fail, or it got slower than 0.5 s and twice its last hour _(P4a)_                |
| **Kubernetes-level trouble**                  | kube-state-metrics and the events: CrashLoop, OOMKill, Pending pods, drained nodes, a stuck Argo CD sync _(collected: P5)_                                    |
| **what changed**                              | Argo CD's sync history (the commit), rollouts, restarts _(collected: P5)_                                                                                     |

Switched on with `enable_aiops = true` in `terraform/platform/terraform.tfvars` (it needs `enable_observability`).
How it works and how to check it: [03-traces-and-general-alerts.md](../guides/aiops/03-traces-and-general-alerts.md).

### What the application does

The minimum: it is deployed the platform's way, as a folder under `k8s/apps/<app>/` that Argo CD syncs (the template's
README, "Building a project"). Nothing else is required.

Each of these makes the diagnosis better, and none is required:

| Extra                                                           | What it adds                                                                                                                                                                                                                                                               |
| --------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **JSON logs** with `timestamp`, `service`, `level`, `trace_id`  | every field is evidence; a log line is linked to its trace                                                                                                                                                                                                                 |
| **the OpenTelemetry SDK** in the code                           | richer traces than zero-code: what happens inside the process, your own spans and attributes. Send to `OTEL_EXPORTER_OTLP_ENDPOINT=http://tempo.aiops.svc.cluster.local:4318` and label the pods `aiops.platform/tracing: sdk`, so Beyla does not trace them a second time |
| **its own alert rules** (a PrometheusRule in its folder)        | alerts on what only the app knows ("orders are not being paid"), beside the platform's general ones                                                                                                                                                                        |
| **a runbook per alert**, linked from the rule (`runbook_url`)   | the diagnosis can point a person to the right page                                                                                                                                                                                                                         |
| **its own metrics** (`/metrics` and a PodMonitor in its folder) | numbers the traces do not have: queue depths, pool sizes, business counters                                                                                                                                                                                                |
| **the same service name everywhere** (`service.name`)           | the analyzer joins the alerts, logs, traces and metrics of a service by its name; a log line with `trace_id` and `span_id` is joined to its span's service even under another name                                                                                         |
| **a `dependency` label** on an alert about another service      | an alert measured in one service about one it calls (a circuit breaker opening towards the payment provider) counts for the one it names, not for the one that measured it                                                                                                 |

### Checking that it works

1. Deploy the app (merge its folder).
2. Check that its services show up in Tempo's service graph and its logs in Loki (`./scripts/ui.sh grafana`).
3. **Cause one alert on purpose** (an error, a slow call, a killed pod) and read the analyzer's diagnosis: the
   **AIOps: alerts and diagnoses** dashboard in Grafana (a line per diagnosis, a mark on the time axis), or
   `./scripts/aiops-snapshot.sh diagnoses`. An alert that never fired has never been tested.

## 2. Measure how well it is analyzed (optional)

A quality check: incidents whose cause you know, the analyzer's answers for them, and the platform's scorer comparing
the two. Nothing here is needed for the analyzer to work.

### What to provide

For each incident, a folder with:

- **a snapshot**: what the platform knew around the incident (alerts, changes, metrics, logs, traces);
- **a `truth.json`**: what really happened (the cause's service, kind, first step and time window; which alert is
  nearest to the cause; which deploy was guilty; or "no incident").

The formats, field by field: [formats.md](formats.md). Two working examples to copy:
[examples/incidents](../../examples/incidents).

### Where to keep the files

```text
<collection>/
  dev/<incident-id>/        incident.json, alerts.json, changes.json, metrics.jsonl, logs.jsonl, traces.jsonl, truth.json
  holdout/<incident-id>/    the same; about a quarter of the incidents, scored once at the end
```

- **Small, hand-written incidents** can live in your repository, e.g. `aiops/incidents/`.
- **Recorded incidents** are usually too big for git: keep them outside it (a folder in `.gitignore`), and commit the
  program that makes them.
- **Do not let the names give the answer away:** `incident-07`, not `bad-release-3`.
- **Put a quiet window in each set** (a snapshot with no incident, `"incidents": 0`): saying "nothing is wrong" is part
  of the job.

### Where the incidents can come from

| Source                                                                                                                         | Good for                                                     |
| ------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------ |
| hand-written snapshots, like the examples                                                                                      | checking that the files are read; not a real measurement     |
| faults injected on purpose: `./scripts/aiops-scenario.sh` breaks a Deployment, records the incident and writes its truth       | a real measurement: you know the cause because you caused it |
| real incidents, recorded by the live analyzer (`./scripts/aiops-snapshot.sh get <id>`), the truth written after the postmortem | the most honest test: incidents nobody planned               |

### Running it

```bash
cd apps/analyzer
go run ./cmd/analyzer replay -in <collection> -set dev -out /tmp/answers                  # the analyzer's answers
go run ./cmd/analyzer score  -in <collection> -set dev -answers /tmp/answers              # the report
go run ./cmd/analyzer replay -in <collection> -set dev -out /tmp/naive -method naive      # the yardstick
go run ./cmd/analyzer score  -in <collection> -set dev -answers /tmp/naive
```

- **With the model** (Amazon Nova through Bedrock: your AWS profile needs `bedrock:InvokeModel` on the inference
  profile; a call costs a fraction of a cent):
  `go run ./cmd/analyzer replay -in <collection> -set dev -out /tmp/model -method model -max-calls 50`. The log
  reports the calls, the tokens, the cost, and every answer that fell back to the rules, with the reason.
- **The yardstick:** `naive` blames the first alert's service and the last deploy. The analyzer is worth something
  only if it beats it clearly.
- **`holdout` once, at the end:** change rules and prompts while looking at `dev` only. The report shows `holdout`
  only as an average, so nobody starts tuning on its single results.
- **Below 0 is worse than no answer:** a confident wrong diagnosis loses points; "unknown" with a low confidence does
  not.
