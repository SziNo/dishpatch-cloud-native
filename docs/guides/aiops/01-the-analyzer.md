# AIOps 01. The analyzer: from a snapshot to a diagnosis

> Part of the platform's guides ([docs/guides](../README.md)); the AIOps project's design and notes are in
> [docs/aiops](../../aiops/design.md).

## The problem

An incident fires several alerts, mostly on symptoms. The analyzer has to name the one service that holds the cause,
the kind of cause and the first step, and say which alert is nearest to the cause and which deploy is guilty, citing
the facts it rests on. It must do that for any application, knowing none.

## The pieces

| Package (`apps/analyzer/internal/`) | What it does                                                                                            |
| ----------------------------------- | ------------------------------------------------------------------------------------------------------- |
| `model`                             | the analyzer's data shapes: an incident with its alerts, changes, metric series, log lines, traces      |
| `snapshot`                          | reads a snapshot folder into the model ([formats.md](../../aiops/formats.md)); never opens `truth.json` |
| `pipeline`                          | `Rules` (steps 1-3, no model) and `Naive` (the yardstick)                                               |
| `diagnosis`                         | the answer's format, its closed lists, its validation; writes and reads answers                         |
| `truth`                             | reads `truth.json`; only the scorer imports it                                                          |
| `score`                             | the platform's scorer: one diagnosis against its truth                                                  |
| `run`                               | the two commands: `replay` a collection, `score` the answers                                            |

## The picture

```mermaid
flowchart LR
    S["snapshot folder<br/>incident, alerts, changes,<br/>metrics, logs, traces"] --> R[snapshot.Read]
    R --> M[model.Incident]
    M --> P1["1 the case<br/>alerts in time order"]
    P1 --> P2["2 topology and changes<br/>who calls whom (traces),<br/>deploys, starts, events"]
    P2 --> P3["3 ranking<br/>signals per service"]
    P3 --> D["diagnosis<br/>+ evidence ids"]
    T["truth.json"] --> SC[score.Incident]
    D --> SC
    SC --> REP["report<br/>dev per incident,<br/>holdout as an average"]
```

## The code

### Step 1: the case

A snapshot is one window, so its alerts are one case. They are sorted by the time they fired; with no alert at all,
the answer is "no incident". `Watchdog` and `InfoInhibitor` are dropped first: they fire by design.

**One name per service.** Telemetry often names a service twice: its SDK reports `shop-api` in traces and alerts, the
log collector `api` (the container). A log line that carries its trace and span id belongs to that span's service;
what no log joins, the name joins when exactly one trace or alert name ends in `-api`. Without this, a service's
signals were split between two candidates (Dishpatch, 2026-12-30). (Grouping alerts of several incidents in a live stream comes with the webhook, phase P5.)

### Step 2: the topology and the changes

- **Who calls whom:** in every trace, a span whose parent belongs to another service is a call from the parent's
  service to its own. No service map is written by hand.
- **What changed:** a `deploy` up to 15 minutes before the first alert, a `rollback` after it, a `start` of a service
  that was not running before (a job, another workload), and Kubernetes events: an OOMKill, a crash loop, a failed
  probe. An event names a pod (`pod/cart-7d9f8-x2k4p`); the service is found by the pod's name.

### Step 3: the ranking

Every service collects points from its signals:

| Signal                                                        | Points                | Why                                                        |
| ------------------------------------------------------------- | --------------------- | ---------------------------------------------------------- |
| its own alerts (by name, at most 2); +1 if it fired the first | 1-3                   | an alert is a sign, but often a symptom                    |
| a deploy of it just before the first alert                    | 3                     | most incidents follow a change                             |
| an OOMKill or a crash loop                                    | 3                     | the platform saw it fail                                   |
| it started during the window, and has no alert of its own     | 2.5                   | a job using a shared resource: the others' slowness is its |
| failed traces in which its span is the deepest error          | up to 2 (its share)   | the error starts there; the callers only pass it on        |
| error log lines                                               | up to 1.5 (its share) | the service itself says something is wrong                 |
| the most own time in slow traces (2 seconds at least)         | 2                     | the slowness is spent there                                |
| called by an alerting service, with signs of its own          | 1                     | the cause is usually downstream of the symptoms            |
| errors of its own, called by a failing service                | 2                     | the deepest failing service: errors flow up the calls      |
| errors of its own, but it calls a failing service             | -1.5                  | more likely the victim than the cause                      |
| its errors started first                                      | 1                     | errors spread from the cause to the others                 |

**What counts as an error.** A failed span counts for its service, with three exceptions. A 4xx answer is not a fault
(a declined card, a missing page), except 408 and 429. A client call that got no answer (no span of the callee, or the
callee answered 5xx, 499 or nothing) is the callee's error. An outside client's root span (a load generator calling the
public address) counts for no one: it only saw the failures. Errors and slowness of a service that neither alerts nor
is called by one that alerts count half (slowness a quarter): they are background.

**An alert about a dependency.** An alert measured on one service about another (a circuit breaker towards the payment
provider, measured in the api) can name it in a `dependency` label; it then counts for that one.

**A pod's events belong to its service.** A Kubernetes event names the pod (`Pod/api-5b9df44565-bmvqp`); it counts
for the workload the pod's name starts with, matched against the names as they came (`api`) and then renamed like the
rest (`dishpatch-api`). Matched after the renaming, a memory leak's restarts went to `platform` (2026-12-31).

The service with the most points is the cause. Its signals pick the category and the first step, in this order: a
deploy of a new version (`bad_release`, `rollback`) or of a setting (`bad_configuration`); an OOMKill (`memory_leak`,
`restart`); a newcomer (`resource_contention`, `stop_job`); **slow database calls** (five or more, and one in twenty
at least, took half a second or more: `slow_query`, `fix_code`; before the alert words, because slow queries exhaust
a connection pool too); then **the words of its alerts' names** (split at capitals: `DatabasePoolExhausted` is
"database pool exhausted"):

| Words in the alert names                            | Category              | First step         |
| --------------------------------------------------- | --------------------- | ------------------ |
| memory high, memory growing, out of memory, oom     | `memory_leak`         | `restart`          |
| pool exhausted, full, starved; too many connections | `connection_leak`     | `restart`          |
| dead letter, poison                                 | `bad_input`           | `remove_bad_input` |
| falling behind, stuck, stalled, not processing      | `stuck_work`          | `restart`          |
| backlog, messages old, start late, lag              | `slow_processing`     | `scale_out`        |
| slow query                                          | `slow_query`          | `fix_code`         |
| connections unstable, dropped; reconnect            | `dropped_connections` | `restart`          |

With none of them, **its own error lines**: five or more saying a connection pool ran out ("The connection pool has
been exhausted", "too many connections") make it `connection_leak` (the queries are fast, or the step before would
have said `slow_query`). Then a crash (`unavailable`). Then **the answers**: when most of its failures are calls that
got no answer or its own 502, 503 and 504, it is `unavailable`; other errors are `errors`; the slowest service is `slow_responses` (`contact_provider` when
it only answers calls). Its earliest alert is the
"cause" alert; its deploy is the guilty one. Every signal used becomes a piece of evidence with an id, cited by the
cause.

The points were a first guess, written before any recorded collection was scored; the error rules and the last three
rows came from the first tuning on Dishpatch's seven live recordings (2026-12-30 and 31: on the first seven the rules went from 5.3 to 81.0, the model from 21.0 to 81.0; on the eight
recorded later, which the tuning had not seen, the model scored 44.0 live, then 80.6 after a fourth round: guide 09). The fourth round used those eight too, so all fifteen are `dev` now: a check on cases
the rules have not seen needs new incidents.

### The score

[formats.md, "The score"](../../aiops/formats.md#the-score): 70 points for the causes, 20 for the alerts' roles, 10 for
the deploys; a confident mistake costs more than "unknown". The holdout set is reported only as an average.

## Check it

```bash
cd apps/analyzer
go test ./...
go run ./cmd/analyzer replay -in ../../examples/incidents -set dev -out /tmp/answers
go run ./cmd/analyzer score  -in ../../examples/incidents -set dev -answers /tmp/answers
go run ./cmd/analyzer replay -in ../../examples/incidents -set dev -out /tmp/naive -method naive
go run ./cmd/analyzer score  -in ../../examples/incidents -set dev -answers /tmp/naive
```

On the two hand-written examples the rules score 100 and the naive method 71.5 on average (43 on the bad release: the
right service, but the wrong kind, and the rollback blamed instead of the deploy). A full score on examples written by
hand proves that every signal is read, not that the rules are good: that is measured on recorded collections.

## When it fails

| Symptom                                       | Cause, fix                                                                                                          |
| --------------------------------------------- | ------------------------------------------------------------------------------------------------------------------- |
| `no snapshots under ...`                      | the layout is `<collection>/<set>/<incident>/incident.json`; `-in` is the collection                                |
| `format 2, this analyzer reads format 1`      | a snapshot from a newer writer: update the analyzer                                                                 |
| `a log line needs a timestamp and a service`  | the snapshot's writer must give every log line both; the live analyzer takes the service from the pod's labels (P5) |
| every answer blames the first alert's service | no traces and no error logs in the snapshots: the rules have nothing else to go on                                  |
| `go: downloading go1.27...` on `go run`       | the local Go is older; it fetches the version `go.mod` names (needs network once)                                   |
