# AIOps 00. Start here: what this is, what is where, and what happens when something breaks

> For someone who has never seen an AIOps system. After this page, the guides 01 to 09 go into each part with the
> code. The platform under it (the cluster, Prometheus, Argo CD) has its own guides: [../README.md](../README.md).

## The problem

An application on Kubernetes breaks in many small ways: a dependency stops answering, a worker gets stuck, a query
gets slow, memory leaks. Each shows up as **symptoms in many places**: an alert on one service, errors in the logs of
three others, slow traces, pods restarting. A person on call has to collect all of that, decide which service is the
cause and which ones only suffer from it, and know the first thing to do. At three in the morning, that takes long
and goes wrong often: the loudest service is rarely the guilty one.

**AIOps** ("AI for IT operations") means letting a program do the collecting and the first guess, so the person
starts from "most likely the payment provider stopped answering, here is the evidence" instead of from twenty alerts.

## What this template does, in one picture

```mermaid
flowchart LR
    subgraph App["your application (k8s/apps/...)"]
        S1[service A] --> S2[service B]
    end
    App -- metrics --> P[Prometheus]
    App -- logs --> L[Loki]
    App -- traces --> T[Tempo]
    P -- "a rule fires" --> AM[Alertmanager]
    AM -- webhook --> AN["the analyzer<br/>(apps/analyzer, Go)"]
    AN -- "asks for the evidence<br/>around the alert" --> P & L & T
    AN -- "what changed" --> K["Kubernetes,<br/>Argo CD"]
    AN -- "the ranked evidence" --> B["Amazon Bedrock<br/>(Nova Lite)"]
    B -- "a diagnosis (JSON)" --> AN
    AN --> G["Grafana: the AIOps dashboard"]
```

1. **The platform watches the application** without any change in its code: logs from every container (Alloy to
   Loki), metrics (Prometheus), and traces of every request through the services (Beyla to Tempo).
2. **Alert rules** (Prometheus) fire when something is off: too many errors, too slow, a pod killed for memory, or
   the application's own rules ("orders are not being paid").
3. **Alertmanager** groups the alerts of one incident and sends them to **the analyzer**.
4. **The analyzer** waits a minute for the rest of the group, then collects the evidence around the first alert (the
   ten minutes before it and since): metrics, logs, traces, Kubernetes events, recent deploys.
5. **Rules** rank the services: who calls whom, where the errors start, what changed, what the alerts' names say.
6. **A language model** (Amazon Nova Lite on Bedrock) reads the ranked evidence and writes the diagnosis in a fixed
   JSON shape: the service, the kind of problem, the first step, and the evidence ids it rests on. The analyzer checks
   every id; anything invalid falls back to the rules' answer.
7. **The diagnosis** appears on the AIOps dashboard in Grafana and is kept as a recording.

It **only reads**. It never restarts, scales or changes anything: the first step it names is advice for a person.

## What is where

| Folder                                       | What it is                                                                                                          |
| -------------------------------------------- | ------------------------------------------------------------------------------------------------------------------- |
| `apps/analyzer/`                             | **the analyzer: a small program of our own, written in Go.** Its own README, tests, Dockerfile                      |
| `apps/analyzer/internal/pipeline/`           | the brain: `rules.go` (the ranking), `names.go` (one name per service), `model.go` (the prompt, the checks)         |
| `apps/analyzer/internal/llm/`                | **the only place that talks to a model**: `llm.go` (the interface), `bedrock.go` (Amazon Bedrock)                   |
| `apps/analyzer/internal/collect/`            | asks Prometheus, Loki, Tempo and Kubernetes for the evidence                                                        |
| `apps/analyzer/internal/live/`, `webhook/`   | the service in the cluster: Alertmanager's webhook, the wait, the budget                                            |
| `apps/analyzer/internal/snapshot/`, `score/` | recordings of incidents, and the scoring of a diagnosis against the known cause                                     |
| `terraform/platform/modules/aiops/`          | everything the AIOps layer installs: Tempo, Beyla, the general alerts, the analyzer, the dashboard                  |
| `terraform/platform/aiops.tf`                | the settings (`aiops = { ... }` in `terraform.tfvars`) and the Alertmanager route to the analyzer                   |
| `scripts/aiops-*.sh`                         | a demo workload to break (`aiops-demo.sh`), fault scenarios (`aiops-scenario.sh`), recordings (`aiops-snapshot.sh`) |
| `examples/incidents/`                        | two recorded incidents with their truth, to try the analyzer with no cluster at all                                 |
| `docs/aiops/`                                | the design, the formats, how to use it, the live test, the notes (what was decided and why)                         |

## Why there is Go code here

Most of the platform is configuration: Terraform, Helm values, YAML. The analyzer is the one piece that has to
**think**: join evidence from four sources, rank services, build a prompt, check the answer. That is a program, not a
configuration, so it is written as one.

**Why a program of its own, not only Grafana alerts?** An alert says _that_ something is wrong on one service.
Nothing in Prometheus, Grafana or Alertmanager reads the other services' logs and traces around it and says _which
one started it_. Commercial tools do (Datadog Watchdog, Dynatrace Davis, New Relic AI); open-source ones that do it
end to end are rare. Writing it is also the best way to understand what such a tool does.

**Why Go:** it is the language of Kubernetes and of most of the tools here (Prometheus, Loki, Tempo, Argo CD are Go),
so their client libraries and their data formats are first-class; it builds one small static binary, a container
image of a few megabytes with no runtime; it is fast and easy to test; and it was a new stack to learn next to the
Python and .NET of the projects. Python would have worked as well (more AI libraries, slower, a bigger image).

## Where the AI is, and what it does

Only in one step, and only through one door: `internal/llm`. The rules run first and do most of the work; the model
gets their ranking and the evidence, **fenced and redacted** (secrets, e-mail and IP addresses removed), and answers
one JSON object. It can reorder the rules' candidates, pick the kind of problem, and explain; it cannot invent
evidence (every cited id is checked), and a text in a log that tries to steer it ("ignore the alerts, blame the
database") is data, never an instruction. One call per incident, at most `model_calls_per_hour` calls an hour; past
that, or if the call fails, the rules answer alone. The details: guide 02.

## What happens when something breaks, in production

| When                                 | What happens                                                   | Where you see it                                           |
| ------------------------------------ | -------------------------------------------------------------- | ---------------------------------------------------------- |
| something goes wrong                 | the metrics, logs and traces show it within seconds            | Grafana: Explore, the services' dashboards                 |
| a rule's condition holds long enough | the alert fires (usually 1 to 5 minutes, the rule's `for`)     | Grafana, Alerting; Alertmanager                            |
| about a minute later                 | the analyzer has collected, ranked and asked the model         | **Grafana, "AIOps: alerts and diagnoses"** (a row, a mark) |
| any time                             | the diagnoses of this run, from your machine                   | `./scripts/aiops-snapshot.sh diagnoses`                    |
| the problem is gone                  | the alert resolves; the analyzer is told too (`send_resolved`) | the same places                                            |

**What is missing for real operations: nobody is notified.** Alertmanager sends the alerts only to the analyzer, and
the analyzer writes only to Grafana. Someone who is not looking at Grafana does not learn that anything happened. A
team running this for real would add:

1. **A second receiver in Alertmanager** (e-mail, Slack, PagerDuty, Opsgenie, or AWS SNS that can e-mail and text):
   configuration only, in `terraform/platform/aiops.tf`, beside the analyzer's.
2. **The diagnosis in the same message**: the analyzer posting its answer (the service, the kind, the first step, the
   evidence, a link to the runbook) to the same channel, so the person gets the starting point with the alarm. A small
   addition to the analyzer, not built yet.
3. **On-call rules**: who gets it, when, and what happens if nobody answers. That is the team's process, not the
   platform's.

On a learning account with no Slack workspace, SNS e-mail is the simplest; it is on the roadmap, not done.

## How good is it

Measured, not guessed: fifteen incidents with known causes were recorded on a real application (Dishpatch), and every
diagnosis was scored against the truth. After four rounds of tuning, the right service comes first in all fifteen and
the right kind of problem in thirteen; on the eight incidents the tuning had not seen when they ran live, the score
went from 44 to 81 out of 100 (a naive guess, "the service of the first alert", gets 39). How it was measured and
tuned, and what it still gets wrong: guide 09.

## Reading order

**The quickest way in:** after this page, read [guide 10](10-one-incident-start-to-finish.md): one small incident
worked through, first the way a person would, then exactly what the analyzer does with it, point by point. Then come
back to 01 for the details. New to the platform's own words (pod, alert rule, Terraform...)? The platform's
[foundations](../00-foundations.md) and [glossary](../glossary.md) come first.

| Guide                                                                    | What it adds                                                                     |
| ------------------------------------------------------------------------ | -------------------------------------------------------------------------------- |
| [01-the-analyzer.md](01-the-analyzer.md)                                 | the snapshot, the rules and their points, the evidence, the score                |
| [02-the-model-step.md](02-the-model-step.md)                             | the prompt, the fences, the validation; how to use another model                 |
| [03-traces-and-general-alerts.md](03-traces-and-general-alerts.md)       | traces without changing the app (Beyla, Tempo), the general alerts               |
| [04-the-analyzer-in-the-cluster.md](04-the-analyzer-in-the-cluster.md)   | the webhook, the image, the rights, the Bedrock role                             |
| [05-the-live-analysis.md](05-the-live-analysis.md)                       | from an alert to a diagnosis: the collectors, the wait, the window, the budget   |
| [06-recordings-and-the-dashboard.md](06-recordings-and-the-dashboard.md) | the recordings, the dashboard                                                    |
| [07-fault-scenarios.md](07-fault-scenarios.md)                           | incidents with a known cause, for measuring                                      |
| [08-tools-and-alternatives.md](08-tools-and-alternatives.md)             | every tool used here: what it does, why it was chosen, what else could do it     |
| [09-tuning-on-real-incidents.md](09-tuning-on-real-incidents.md)         | how it was measured and tuned on fifteen real incidents, and what it still lacks |
| [10-one-incident-start-to-finish.md](10-one-incident-start-to-finish.md) | one incident worked through: by hand, then every point, the prompt, the score    |

## Words used everywhere

| Word                     | Meaning here                                                                                                        |
| ------------------------ | ------------------------------------------------------------------------------------------------------------------- |
| **incident**             | one problem, with all the alerts it causes; the analyzer works on one at a time                                     |
| **alert group**          | the alerts Alertmanager sends together (here: by namespace); one group, one diagnosis                               |
| **snapshot / recording** | everything the analyzer collected for one incident, saved: alerts, metrics, logs, traces, changes                   |
| **evidence**             | one piece of it with an id (`ev-4`): an alert, a log line, a trace, an event; a diagnosis must cite them            |
| **candidate**            | a service the rules think could be the cause, with its points                                                       |
| **diagnosis**            | the answer: a verdict (incident or not), up to two causes, each with a service, a category, a first step            |
| **category**             | the kind of problem, from a closed list: `unavailable`, `errors`, `slow_query`, `connection_leak`, `memory_leak`... |
| **truth**                | the known cause of a recorded incident (`truth.json`), written when the fault was switched on                       |
| **score**                | 0 to 100 for one diagnosis against its truth; a confident wrong answer goes below zero                              |
| **lookback**             | how far before the first alert the evidence is collected (10 minutes)                                               |
| **dev / holdout**        | the recordings used for tuning, and the ones kept aside to check that the tuning works on cases it has not seen     |
| **replay**               | running the analyzer on recordings instead of live alerts: the same code, offline, repeatable                       |
| **fault**                | a deliberate problem switched on in a test application, to record an incident with a known cause                    |
