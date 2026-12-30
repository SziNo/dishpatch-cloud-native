# AIOps 05. The live analysis: from an alert to a diagnosis in the cluster

> After [04-the-analyzer-in-the-cluster.md](04-the-analyzer-in-the-cluster.md): the analyzer receives the alerts;
> now it reads what happened around them, and says what it thinks the cause is.

## The problem

Offline, a snapshot holds everything: the alerts, what changed, the metrics, the logs, the traces. Live, an alert
arrives alone. The analyzer must gather the rest itself, from the platform's stores, for the right time window and
the right services, and then run **the very pipeline replay and score measure**, so that a live diagnosis is as good
as the measured one, no better and no worse.

## The pieces

| Piece               | Where                            | Job                                                                                                                            |
| ------------------- | -------------------------------- | ------------------------------------------------------------------------------------------------------------------------------ |
| `collect.Collector` | `apps/analyzer/internal/collect` | reads a window from every source into the same `model.Incident` a snapshot gives                                               |
| Prometheus          | `collect/prometheus.go`          | the AIOps recording rules: requests, errors, error ratio, p95 latency per service                                              |
| Loki                | `collect/loki.go`                | the error-looking lines of the namespaces; each line's level, message and trace id (JSON, logfmt, text)                        |
| Tempo               | `collect/tempo.go`               | the failed and slow traces (TraceQL): who calls whom, where errors start                                                       |
| Kubernetes, Argo CD | `collect/kube.go`                | what ran, the deploys and rollbacks (from the ReplicaSets), new services, events, OOM kills, node events; the commit of a sync |
| `live.Live`         | `apps/analyzer/internal/live`    | waits for an alert group to settle, collects, diagnoses, logs and keeps the result                                             |
| the flags           | `modules/aiops/analyzer.tf`      | the sources' in-cluster addresses, the method, the model's hourly budget                                                       |

## The picture

```mermaid
flowchart LR
    AM["Alertmanager"] -- "notification<br/>(an alert group)" --> W["webhook"]
    W --> S["settle 60 s<br/>(the group's other alerts)"]
    S --> C["collect the window<br/>first alert - 30 min .. now"]
    C --> P["Prometheus<br/>RED series"]
    C --> L["Loki<br/>error lines"]
    C --> T["Tempo<br/>failed, slow traces"]
    C --> K["Kubernetes, Argo CD<br/>changes, events"]
    P & L & T & K --> I["model.Incident"]
    I --> R["the rules"]
    R --> M{"model on,<br/>budget left?"}
    M -- yes --> N["Nova, held to<br/>the evidence"]
    M -- no --> D["the diagnosis"]
    N --> D
    D --> O["a JSON log line (Loki)<br/>GET /diagnoses"]
```

## The code

**One analysis per set of new alerts.** Alertmanager sends a group (by default, the alerts of one namespace) and
sends it again as it changes. Only the group's **new** firing alerts count: those not analyzed before (an alert is its
fingerprint and its start, so one that resolves and fires again is new). The first notification with new alerts starts
a 60-second wait (`-settle`); later ones only replace the list. A group re-sent with nothing new, or with only
resolved alerts, starts nothing. One analysis runs at a time: the sources and the model are never hammered.

Why only the new ones (the live test, P7): an incident that began while an earlier one's alerts still fired came in
the same group; with the old alerts in it, the window was anchored on the old first alert, and the new cause (a
deploy minutes later) looked like it came after the incident had started.

**The window** runs from 10 minutes before the group's first alert (`-lookback`, set by `aiops.analyzer_lookback`;
the binary's own default is 30 minutes) to now, in the namespaces the alerts name (`namespace`, `k8s_namespace_name`)
and their services. The rules then look back from the first alert for the changes that matter; the extra time gives
what ran before.

Why 10 minutes (Dishpatch's live session, 2026-12-30): with 30, two incidents started a few minutes apart shared
their evidence, and the model blamed the second on the first one's finished errors. When you test incidents one
after the other, wait at least the lookback after the previous one's alerts have resolved, not after its fault was
switched off: alerts take a few minutes to resolve.

**Every source is optional.** A source that is not configured, or fails, becomes a warning in the result, and the
analysis goes on with the rest. Without Tempo there is no topology; without Kubernetes no deploys; the rules still
rank what they have. A collection takes at most 30 seconds per source and two minutes in all.

**Deploys from the ReplicaSets.** Each version of a Deployment is a ReplicaSet with a revision number. A new
ReplicaSet created in the window is a deploy (the image tag that changed, or `configuration` if only the pod spec
did). An older ReplicaSet taking over again is a rollback; its time is the Deployment's `Progressing` condition. An
Argo CD sync within two minutes gives the deploy its commit. An OOM kill leaves no event in the namespace, so the
pods' last container state is read too.

**Logs are read where they are,** not reshaped in Alloy: Loki filters the error-looking lines, the newest ones when
there are more than the limit (the oldest ones crowded out a new cause in the live test), and the analyzer reads each
one as JSON, logfmt or plain text. No change in the observability stack, and lines stored before work too.

**The model** runs only with `-method model` and only while the hourly budget lasts (`model_calls_per_hour` in the
tfvars; 0 means the rules alone and no Bedrock call at all). After the budget, and whenever the model's answer fails
a check, the rules' diagnosis stands: the result then says `"method": "rules"`, with the reason in `fallback`, and so
does the dashboard.

**The result** is one JSON log line (`"msg":"diagnosis"`: the cause, its kind, the first step, the confidence, the
explanation, the cost) and an entry in `GET /diagnoses` (the full diagnosis, what was collected, the warnings).

## Permissions in this part

Nothing new: the read-only ClusterRole and the Bedrock role of [04](04-the-analyzer-in-the-cluster.md) were made for
this. The analyzer reads Prometheus, Loki and Tempo inside the cluster, with no credentials (they have none).

## Check it

Without a cluster:

```bash
cd apps/analyzer
go test ./internal/collect/ ./internal/live/   # fake Prometheus, Loki, Tempo, Kubernetes; the settle, the budget
ANALYZER_WEBHOOK_TOKEN=a-local-token-of-16+ go run ./cmd/analyzer serve -listen 127.0.0.1:8080 -settle 5s
```

Against a real cluster from your machine (read-only):

```bash
kubectl proxy --port 8001 &
kubectl -n monitoring port-forward svc/kube-prometheus-stack-prometheus 9090 &
kubectl -n monitoring port-forward svc/loki 3100 &
kubectl -n aiops port-forward svc/tempo 3200 &
ANALYZER_WEBHOOK_TOKEN=a-local-token-of-16+ go run ./cmd/analyzer serve -listen 127.0.0.1:8080 \
  -kube-api http://127.0.0.1:8001 -prometheus http://127.0.0.1:9090 -loki http://127.0.0.1:3100 -tempo http://127.0.0.1:3200
```

In the cluster (phase P7):

```bash
kubectl -n aiops logs deploy/analyzer | grep '"msg":"diagnosis"'
./scripts/aiops-snapshot.sh diagnoses                     # the last diagnoses, in full
```

## When it fails

| Symptom                                               | Cause, fix                                                                                                 |
| ----------------------------------------------------- | ---------------------------------------------------------------------------------------------------------- |
| `warnings: ["kubernetes: ... status 403 ..."]`        | the ClusterRole lacks a resource, or the pod runs without its ServiceAccount                               |
| `warnings: ["tempo: ... status 400 ..."]`             | a TraceQL query Tempo does not accept (an older Tempo): the search syntax is in `collect/tempo.go`         |
| every diagnosis `unknown` with `collected: changes 0` | the alerts carry no namespace label, so nothing is asked of Kubernetes and Loki: add one to the alert rule |
| `fallback: the model's hourly budget is used up`      | `model_calls_per_hour` reached: the rules answered; raise it on purpose, it is the cost ceiling            |
| no `diagnosis` line after an alert                    | the notification had only resolved alerts, or the analysis is still waiting (`-settle`) or collecting      |
