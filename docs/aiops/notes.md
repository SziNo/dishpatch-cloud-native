# The AIOps platform: notes

Every step, its decisions with the alternatives, and the fixes, in the order they happened. The platform underneath
has its own notes: [docs/notes.md](../notes.md) (the template's, kept unchanged here).

## Phase 0: the repository

**What was done**

- The repository is a **clone** of [eks-platform-template](https://github.com/SziNo/eks-platform-template) with its
  whole history, not a copy made with GitHub's "Use this template" button.
- Two remotes: `origin` (this repository) and `upstream` (the template, fetch only).
- The README is this project's; the template's guides and notes stay as they are, under `docs/`.
- This project's own documents live in `docs/aiops/`: the design, these notes, the check questions.
- The analyzer's frame: `apps/analyzer` (Go 1.27, standard library only so far), its CI (`analyzer-ci.yml`: vet and
  the tests with the race detector, golangci-lint, govulncheck).

```bash
gh repo create SziNo/aiops-platform-template --public --description "..."
git clone https://github.com/SziNo/eks-platform-template.git aiops-platform-template
cd aiops-platform-template
git remote rename origin upstream
git remote set-url --push upstream DISABLED   # nothing can be pushed to the template from here by mistake
git remote add origin https://github.com/SziNo/aiops-platform-template.git
git push -u origin main
```

**Why: the decisions**

| Decision                     | Chosen                               | Instead of                                                                                                                           |
| ---------------------------- | ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------ |
| How the repository was made  | a clone, the template as `upstream`  | "Use this template": a repository with no shared history; the first `git merge upstream/main` refuses ("unrelated histories")        |
| Where this project's docs go | new files in `docs/aiops/`           | editing the template's `docs/notes.md`: every template update would conflict in it                                                   |
| The README                   | this project's own                   | the template's: it describes another repository; the one file that conflicts on an update, accepted                                  |
| The analyzer's CI            | its own workflow, no `paths:` filter | inside `terraform-pr.yml` (a template file: conflicts); a `paths:` filter (a required check that never starts blocks a pull request) |

**The upstream rule.** Nothing moves by itself. A change for every project on the platform (a Karpenter fix, a script)
goes into the template first, by a pull request there; then here:

```bash
git fetch upstream
git switch -c sync-template
git merge upstream/main
git push -u origin sync-template && gh pr create --fill
```

A change only for AIOps stays here, in new files wherever possible, so that the merge rarely conflicts. Nothing goes
from here to the template.

**Open**

- The analyzer's checks are not required by the ruleset yet: `github-setup.sh` (a template file) lists the required
  checks; they are added when the repository's settings are made (before the first live build).

## Phase 1: the design

[design.md](design.md): what the analyzer does, the three filters before the model, the data model, the model step and
its safety, how it is measured, what the platform gets, the app contract, the decisions, the phases.

**The two decisions that shape the rest**

- **Offline first.** Snapshots of incidents with known causes let the whole pipeline be built and scored on a laptop:
  no cluster, no cost, minutes per try, and a number for every change. Building against a live cluster instead would
  cost hours of EKS per try and give no ground truth.
- **The platform first, a project after it.** This repository is finished, tested live with generic example workloads
  and declared done before any application is put on it. A project on it is a separate repository with its own plan,
  made from this one the way the earlier projects were made from the template.

## Phase 2a: the formats, and no application built in

**What was done**

- [formats.md](formats.md): the platform's own three formats (snapshot, truth, diagnosis), the folder layout of a
  collection, where a project keeps its files, the closed lists, and the score.
- [examples/incidents](../../examples/incidents): two hand-written snapshots of a made-up shop (`web`, `cart`,
  `payments`) with their truth: a bad release found by a deploy, an error, a failed probe and a rollback; and a quiet
  window with no incident.
- `apps/analyzer/internal/model`: the analyzer's data shapes; `internal/snapshot`: the reader (the optional files may
  be missing, the line files plain or gzipped, `truth.json` never opened), with tests on the examples.

**Why: the decisions**

| Decision                           | Chosen                                                                                                    | Instead of                                                                                               |
| ---------------------------------- | --------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| Whose formats                      | **the platform's own**, versioned; a project writes them                                                  | reading one application's recorded dataset as it is: the platform would be built around that application |
| Whose scorer                       | the platform's, in Go, with the score described in formats.md                                             | an application's scorer: the analyzer's quality would be judged by rules the platform does not own       |
| Where the test incidents come from | hand-written examples here; collections that projects export; later, live incidents saved by the analyzer | only one project's recordings                                                                            |
| A Kubernetes event                 | a fifth kind of change (`event`, `service: platform` below the services)                                  | a separate file: one more format for the same question, "what happened just before?"                     |
| The service names                  | free text, from the data                                                                                  | a closed list: it would name one application's services                                                  |
| The categories and first steps     | closed lists, general ones (`bad_release`, `resource_contention`, `rollback`, `scale_out`...)             | free text: a program cannot score it                                                                     |

The first draft of this phase read one project's dataset directly. It was thrown away before it was committed: the
platform must not know any application. A project that wants its recordings scored exports them in these formats; the
README says how.

## Phase 2b: the scorer, the rules, replay

**What was done**

- `internal/diagnosis` (the answer's format and its validation), `internal/truth`, `internal/score` (the platform's
  scorer, by the rules of formats.md), `internal/pipeline` (`Naive`, the yardstick, and `Rules`, steps 1-3 with no
  model), `internal/run` and the two commands, `analyzer replay` and `analyzer score`.
- [docs/guides/aiops/01-the-analyzer.md](../guides/aiops/01-the-analyzer.md): the first AIOps guide, beside the
  platform's guides (they stay as they are; the AIOps ones get their own folder, and an existing guide gets a few lines
  where AIOps touches it).
- On the hand-written examples: rules 100, naive 71.5.

**Why: the decisions**

| Decision                     | Chosen                                                                                 | Instead of                                                                                            |
| ---------------------------- | -------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------- |
| The first method             | rules, with points per signal                                                          | the model first: no number to beat, and no way to tell whether the model adds anything                |
| Where the cause is           | the deepest failing span, the most own time in slow traces, downstream of the alerting | the first alert's service (the naive method): the first alert is usually a symptom                    |
| The evidence                 | every signal used gets an id, and the cause cites them                                 | an explanation in prose only: a person could not check it, and the model step could not be held to it |
| The scorer's report          | `dev` incident by incident, `holdout` only as an average                               | every result: seeing holdout's single results is the first step of tuning on them                     |
| An invalid or missing answer | 0 points, and counted                                                                  | skipped: an analyzer that fails on hard incidents would look better than one that tries               |
| The verdict's penalty        | -50 times the verdict's confidence                                                     | a flat -50: "I am not sure there is an incident" should cost less than a confident mistake            |

**What this does not prove yet.** The points of the rules were written before any recorded collection was scored, and
the examples were written by hand: 100 on them shows that every signal is read and the scorer works end to end. The
real measure is a recorded collection with many incidents; a project exports one in the platform's formats, and the
rules are tuned on its `dev` set.

## The usage guide, and the smaller app contract

**What was done**

- [how-to-use.md](how-to-use.md): the user's guide, linked from the README. It separates the two uses: having an app's
  incidents analyzed (required: almost nothing) and measuring how well it is analyzed (optional, a quality check).
- The app contract shrank to one required line (deployed as a folder under `k8s/apps/<app>/`); JSON logs, the
  OpenTelemetry SDK, own alerts, runbooks and metrics became optional extras.
- The design's P4 got the zero-code telemetry, and three new open questions: the zero-code tracer, general alert
  thresholds, and where recorded test incidents come from.

**Why**

| Decision                 | Chosen                                                                        | Instead of                                                                                               |
| ------------------------ | ----------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| What an app must do      | be deployed the platform's way; everything else optional                      | five required things (SDK, JSON logs, metrics, rules, runbooks): every team pays before it gets anything |
| Traces without code      | zero-code instrumentation (the OpenTelemetry Operator or Beyla, P4)           | the SDK required: the deepest traces, but a code change in every service of every app                    |
| Alerts without app rules | general rules on Tempo's span metrics, per service                            | only the app's own rules: an app without rules would never be analyzed                                   |
| The usage guide          | its own file, `docs/aiops/how-to-use.md`, summarized and linked in the README | all in the README: the README is the front page; the guide is long and grows with every phase            |
| Test incidents           | recorded collections from more than one source, tuned on `dev` only           | one collection: the analyzer would quietly fit one application                                           |

## Phase 3: the model step

**What was done**

- `internal/llm`: the `Model` interface and the Bedrock client (Converse, temperature 0, a token cap). The first
  outside dependency of the analyzer: the AWS SDK for Go (`config`, `bedrockruntime`).
- `internal/redact`: tokens, keys, passwords, e-mail and IP addresses removed before anything reaches the model.
- `pipeline.WithModel`: the prompt (alerts, deploys, the rules' top 5 candidates, at most 40 pieces of evidence, each
  fenced, redacted and cut), the validation, and the fallback to the rules with the reason. `Rules` now also returns
  its ranked candidates; `Complete` does the deterministic part for both methods.
- `analyzer replay -method model` (`-model-id`, `-region`, `-max-calls`, `-max-tokens`, `-price-in`, `-price-out`),
  with a cost report.
- [docs/guides/aiops/02-the-model-step.md](../guides/aiops/02-the-model-step.md).

**Why: the decisions**

| Decision                      | Chosen                                                                     | Instead of                                                                                                      |
| ----------------------------- | -------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------- |
| What the model sees           | the rules' top candidates and their evidence, not the whole snapshot       | everything: thousands of log lines, a large bill, and the loudest symptom wins                                  |
| What the model decides        | the cause (service, kind, first step, confidence, evidence)                | the whole diagnosis: the alert roles and the guilty deploy follow from the cause; rules do that without error   |
| A planted text in the logs    | fenced evidence, fences broken inside it, and a system prompt that says so | trusting the model: the platform's own example in the design shows why                                          |
| An answer citing an unseen id | rejected, the rules answer                                                 | accepted: a model that invents evidence would be believed                                                       |
| A failed call                 | the rules answer, the reason logged                                        | no answer: 0 points and nothing for the person on call                                                          |
| The client                    | the AWS SDK for Go                                                         | a hand-written SigV4 signer: less code to carry, but the credential chain (profiles, Pod Identity) is the SDK's |
| Temperature                   | 0                                                                          | the default: the same snapshot would get different answers, and a score would not be repeatable                 |

**Not done yet:** a run on a recorded collection (the rules against the model on `dev`, and the planted texts).
The model was called only through the fake in the tests until the first live replay.

## Phase 4a: the telemetry

**What was done**

- A hook in the template first (eks-platform-template, merged here from upstream): `extra_values` on the observability
  module, more kube-prometheus-stack values from the root. The AIOps layer turns on Prometheus' remote-write receiver
  with it, without editing the module.
- `terraform/platform/aiops.tf`: `enable_aiops` and `aiops` (chart versions, trace retention, Tempo's volume, the
  alerts' thresholds), the module call, and two values used in `main.tf` (the write receiver, `aiops` in the GitOps
  deny list).
- `modules/aiops`: the `aiops` namespace, Tempo with its metrics-generator, Beyla, Grafana's Tempo data source, and
  the general alerts as a local chart, with unit tests (`tests/alerts-test.yaml`) run by CI's new `alert-rules` job.
- `teardown.sh` keeps `aiops` for Terraform (like `monitoring`), `cost-estimate.sh` counts Tempo's volume, the tfvars
  example has the new block.
- [docs/guides/aiops/03-traces-and-general-alerts.md](../guides/aiops/03-traces-and-general-alerts.md).

**Why: the decisions**

| Decision                        | Chosen                                                       | Instead of                                                                                                                                                             |
| ------------------------------- | ------------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| The zero-code tracer            | Grafana Beyla (eBPF, a DaemonSet)                            | the OpenTelemetry Operator: real spans inside the app, but it needs cert-manager for its webhook, an agent per language injected into every pod, and Go only with eBPF |
| Where the spans go              | straight to Tempo's OTLP ports                               | through Alloy (the design's first plan): one more hop and an edit of the template's Alloy configuration, for nothing Tempo cannot receive itself                       |
| Where the RED metrics come from | Tempo's metrics-generator, from the spans                    | Beyla's own metrics: they would cover only Beyla's apps; from the spans, an SDK app gets the same metrics under the same names                                         |
| Getting them into Prometheus    | remote write, the receiver turned on through a template hook | editing the observability module here: every later change of it in the template would conflict at the next upstream merge                                              |
| Grafana's data source           | a ConfigMap the Grafana sidecar loads                        | `extra_values`: a list there replaces the module's `additionalDataSources` (Loki would disappear)                                                                      |
| The alerts                      | a local chart (PrometheusRule)                               | `kubernetes_manifest`: the CRD comes with kube-prometheus-stack in the same apply, and the plan would fail (the template's karpenter-nodes reason)                     |
| Error threshold                 | a fixed share, 5 %                                           | against the service's past: a service failing 5 % of the time for a week is not healthy because it is used to it                                                       |
| Latency threshold               | a floor AND a jump against its own last hour                 | a fixed number: a slow-by-nature endpoint would fire all day; a jump alone: a fast service going from 5 ms to 12 ms would fire for nothing                             |
| A quiet service                 | no alert under 0.1 request per second                        | alerting on any error: one failure out of three requests at night is no incident                                                                                       |
| Tempo's storage                 | a gp3 volume, deleted with the namespace                     | S3: survives a teardown, but costs a bucket and a Pod Identity role, and the lab is torn down after every test anyway                                                  |
| One extra span-metrics label    | `k8s.namespace.name`                                         | more labels: each multiplies the series; the namespace is enough to tell two apps' services of the same name apart                                                     |

**Tested without a cluster:** the alerts (promtool, made-up span metrics: errors fire, a quiet service does not, a
CLIENT error is not counted, a service ten times slower fires, an always-slow one does not after its first minutes);
the Terraform formatting; the workflow (actionlint, zizmor); the cost estimate. **Not tested yet:** the charts on a
cluster, Beyla on Bottlerocket's kernel and SELinux, the remote write. That is the live test's job (P7).

**Next, P4b:** the analyzer in the cluster: a webhook for Alertmanager, the image and its Deployment, read-only
rights, the Bedrock role through Pod Identity, the Alertmanager route (the same `extra_values` hook).

## The ruleset

`scripts/github-setup.sh` (from the template) sets the repository up: security features, the Actions token, the
merge settings, the `protect-main` ruleset. Two changes here:

- **Required checks:** the template's four, plus the AIOps layer's four (`analyzer-test`, `analyzer-lint`,
  `analyzer-vuln`, `alert-rules`). Before this, P3 (#5) could be merged with a red vulnerability check; it took a
  second pull request (#6) to fix it.
- **Merge commits allowed,** only for the pull requests that merge the upstream template (`gh pr merge --merge`, as
  in #7). A squash would make the template's commits one new commit here, and the next upstream merge would conflict
  with it. Every other pull request is still squashed.

## Phase 4b: the analyzer in the cluster

**What was done**

- `analyzer serve` (`internal/webhook`): Alertmanager's webhook (payload version 4) with a shared token, the last 50
  notifications kept for `GET /recent`, a JSON log line per notification, a clean stop on SIGTERM. Tests: the alerts
  in the analyzer's shape, the token (missing, wrong, without `Bearer`), bad and oversized payloads, the order.
- The image: `apps/analyzer/Dockerfile` (distroless static, user 65532), `.github/workflows/analyzer-image.yml`
  (build and smoke test on every pull request; push to GHCR from main), `.github/scripts/analyzer-smoke-test.sh`
  (health, 401 without the token, 204 with it, the alert in `/recent`, exit 0 on SIGTERM, a read-only container).
- `modules/aiops/analyzer.tf`: the token (two Secrets), the ServiceAccount and the read-only ClusterRole, the
  Bedrock role through Pod Identity (the cost guardian's policy shape), the Deployment and the Service.
- `aiops.tf`: `analyzer_image` and `bedrock_model_id`, the Alertmanager route through `extra_values`.
- Dependabot: the analyzer's Go modules and base images, weekly.
- [docs/guides/aiops/04-the-analyzer-in-the-cluster.md](../guides/aiops/04-the-analyzer-in-the-cluster.md).

**Why: the decisions**

| Decision                    | Chosen                                                       | Instead of                                                                                                                           |
| --------------------------- | ------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------ |
| Keeping other pods out      | a shared token, compared in constant time                    | a NetworkPolicy: the template's VPC CNI does not enforce them, so it would only look like a check                                    |
| Where Alertmanager keeps it | a mounted Secret, `credentials_file`                         | the token in the Helm values: it would sit in the release's history and in the plan output                                           |
| Where the image lives       | GHCR, pushed with `GITHUB_TOKEN`                             | ECR: one AWS account's registry for a template's image, and a CI role that exists only after the first apply                         |
| The image tag               | the commit SHA; `:latest` refused by the validation          | `:latest`: the Deployment would not change when the image does, and nobody could tell which code runs                                |
| Where it runs               | Terraform (a platform part, like Tempo)                      | Argo CD: the analyzer is the platform's, not an app's, and Argo CD may not deploy into `aiops`                                       |
| Pod security                | the restricted profile met by the pod                        | a `restricted` label on the namespace: Beyla, in the same namespace, is privileged. Moving Beyla out first is a later hardening step |
| The routing                 | every notification to the analyzer, Watchdog still to `null` | only the general alerts: the analyzer also needs the Kubernetes alerts (CrashLooping, OOM) to see the whole incident                 |
| Rights now, code later      | the ClusterRole and the Bedrock role in P4b, used in P5      | rights together with the code: P5 would then change Terraform and Go at once, and be harder to review                                |

**Tested without a cluster:** the Go tests, golangci-lint, a local run of `serve` (health, 204 with the token, the
log lines, the stop); the workflow (actionlint, zizmor); the Terraform formatting. **Not tested yet:** the image build
(CI does it), the Deployment, Pod Identity, Alertmanager's route: the live test (P7).

**After the first merge:** the GHCR package came out public by itself (it is linked to this public repository; from
a private repository it would have to be changed once, the guide's "Check it"), and run
`./scripts/github-setup.sh` again: `analyzer-image` is a required check now too.

## Phase 5a: the live analysis

**What was done**

- `internal/collect`: Prometheus (the AIOps recording rules), Loki (the error-looking lines, each read as JSON, logfmt
  or text), Tempo (failed and slow traces, OTLP JSON), and a small read-only Kubernetes client (deployments,
  ReplicaSets, pods, events, node events, Argo CD Applications), all into `model.Incident`. Every source optional.
- `internal/live`: one analysis per alert group after a settle wait, the window, the rules, the model within an
  hourly budget, a JSON log line and `GET /diagnoses`.
- `analyzer serve`: the source flags, `-method`, `-max-calls-per-hour`; in the cluster the Deployment passes them
  (`model_calls_per_hour` in the tfvars, 0 = the rules alone).
- [docs/guides/aiops/05-the-live-analysis.md](../guides/aiops/05-the-live-analysis.md); the GHCR wording in 04
  corrected (a package linked to a public repository comes out public).

**Why: the decisions**

| Decision               | Chosen                                                               | Instead of                                                                                                               |
| ---------------------- | -------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------ |
| The Kubernetes client  | plain HTTP GETs with the service account token, six lists            | client-go: dozens of modules (and their vulnerabilities to follow) for six read requests                                 |
| Deploys                | from the ReplicaSets (one per version) and the Progressing condition | the events (`ScalingReplicaSet`): EKS keeps events for an hour, and they say nothing about what changed                  |
| Commits                | Argo CD's sync history, matched within two minutes                   | reading git: the analyzer would need the repository and its credentials                                                  |
| Log fields             | read by the analyzer, at query time                                  | parsing in Alloy (the design's plan): an edit of the template's Alloy config, and it would not help lines already stored |
| Which lines            | only the error-looking ones, filtered by Loki                        | all lines of the window: thousands of lines over the network for a count and two examples                                |
| One analysis per group | a settle wait, then the newest alert list                            | one per notification: Alertmanager re-sends a group as it changes, each would cost a collection and a model call         |
| The model's cost       | an hourly budget in calls, the rules beyond it                       | no limit: an alert storm would turn into a Bedrock bill                                                                  |
| A failing source       | a warning, the analysis goes on                                      | no diagnosis: the person on call gets nothing because Tempo was restarting                                               |

**Tested without a cluster:** the collectors against fakes of all four sources (the deploy and rollback from the
ReplicaSets, the Argo CD commit, the OOM kill, the node events, a failing source as a warning, the log formats, the
span ids in base64), the live analysis (one analysis per group, resolved-only ignored, the budget and its renewal,
newest first), golangci-lint, a local `serve` run. **Not tested yet:** the real APIs' answers (TraceQL above all):
the live run (P7).

## Phase 5b: recordings and the dashboard

**What was done**

- `snapshot.Write`: an incident written as a snapshot folder, read back the same (a round-trip test on the examples).
- `analyzer serve -record <dir> -keep-snapshots 30`: after each analysis, its snapshot and the live diagnosis;
  `GET /snapshots` and `GET /snapshots/{id}` (a `.tar.gz` with `snapshot/<id>/` and `answers/<id>.json`).
- `scripts/aiops-snapshot.sh`: list, get, get-all, diagnoses (the port-forward and the token done for you);
  `recordings/` is git-ignored.
- The Deployment: an `emptyDir` for the recordings (1 GiB at most), the record flags.
- The AIOps dashboard (`modules/aiops/dashboards/aiops-overview.json`): the diagnoses from Loki, as rows and as
  marks on the time axis; the general alerts firing; the RED series per service.
- The long `aiops_analyzer_recent_command` output is gone: the script does it.
- [docs/guides/aiops/06-recordings-and-the-dashboard.md](../guides/aiops/06-recordings-and-the-dashboard.md).

**Why: the decisions**

| Decision                      | Chosen                                                         | Instead of                                                                                                              |
| ----------------------------- | -------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------- |
| Where the recordings live     | an `emptyDir` in the pod, downloaded on demand                 | S3: survives a teardown, but a bucket, a role and something left behind after every lab; a PVC: an EBS volume to delete |
| The format                    | the platform's snapshot format, by the package that reads it   | a raw dump of the sources' answers: a second format to convert, and `replay` would not read it                          |
| The download's layout         | `snapshot/<id>/` and `answers/<id>.json`                       | one folder with both: the answers would sit inside a collection, where the scorer must never find them                  |
| Redaction of recordings       | none, stated in the guide and the script                       | redacting at write time: a replay would see different data than the live analysis did                                   |
| Where the person sees it      | a Grafana dashboard reading the analyzer's log lines from Loki | a new store or a chat integration: one more component, and Grafana is already where the alerts and the numbers are      |
| Data sources in the dashboard | drop-downs (template variables)                                | fixed ids: the Loki data source of the template has none, so the dashboard would break on another install               |

**Tested without a cluster:** the round trip of both examples, recording with pruning (2 of 3 kept), the download
read back by `snapshot.Read` and `diagnosis.Read`, bad ids refused; a local `serve` run recording and downloading;
shellcheck; the dashboard JSON parses. **Not tested yet:** the dashboard in a real Grafana (the panels' queries) and
the volume: the live run (P7).

## Phase 6: fault scenarios and the example workload

**What was done**

- `apps/demo`: one small Go service (standard library only): `serve` calls its downstream services and fails as
  told by its environment (error rate, latency, message), holds a memory ballast; `load` sends steady traffic.
  Tests, golangci-lint, and `.github/workflows/demo-image.yml`: two images per commit on GHCR, the healthy one and a
  faulty one (30 % of requests fail), both smoke-tested.
- `k8s/examples/aiops-demo`: frontend → cart → pricing, and the load; restricted pods, no service account token.
- `scripts/aiops-demo.sh` (up, status, down) and `scripts/aiops-scenario.sh` (bad-release, bad-config, oom,
  dependency-down): break, wait for the diagnosis, put back, record, write `truth.json`.
- [docs/aiops/live-test.md](live-test.md): the P7 checklist, from an empty account to an empty account.
- [docs/guides/aiops/07-fault-scenarios.md](../guides/aiops/07-fault-scenarios.md).

**Why: the decisions**

| Decision             | Chosen                                                             | Instead of                                                                                                                     |
| -------------------- | ------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------ |
| The example workload | a small service of our own, three copies calling each other        | a public demo (Online Boutique: eleven services, a lot of memory on small nodes, and its faults are not switched from outside) |
| Its faults           | environment variables, and a faulty image built from the same code | fault endpoints in the code: the scenarios would then need to know the app; with env and images they work on any Deployment    |
| The scenarios' tool  | kubectl, in a script                                               | Chaos Mesh: one more component in the cluster; the four scenarios need nothing it adds. It stays an option for network faults  |
| The truth            | written by the scenario, from the recording                        | written by hand: slow, and the alert ids of a live incident are fingerprints nobody types correctly                            |
| How it is deployed   | `kubectl apply` by a script, not Argo CD                           | Argo CD: it would change a scenario's break back within minutes (git is the source of truth there)                             |
| The demo image tag   | the last commit that touched `apps/demo`, found by the script      | a moving tag (`:main`): the analyzer reads versions from tags, and a moving tag says nothing about what runs                   |

**After the merge:** `./scripts/github-setup.sh` again (`demo-image` is a required check now).

**Tested without a cluster:** the demo's tests and lint, the manifests rendered and checked (kubeconform), the
scripts (shellcheck), the truth-writing jq on an example snapshot (it gives the example's own truth). **Not tested
yet:** everything in the cluster: the live test (P7).

## Phase 7: the live test (2026-12-29)

One pass with [the checklist](live-test.md): project `aiops-platform` in eu-west-1, Karpenter, observability and the
AIOps layer on, GitOps off, the alerts' `for` at 2 minutes. About 1.5 hours from the first apply to the end of the
teardown (10m39s); the estimate was 0.331 USD an hour, about 1 USD in all (Cost Explorer to confirm). `leftovers.sh`:
nothing left.

**What worked, on a real cluster**

- The template's smoke test: 10 of 10 (the remote-write receiver and the Alertmanager route changed nothing for it).
- Beyla on Bottlerocket 1.72 (kernel 6.18): its eBPF programs loaded, it traced the demo with no change in it; Tempo's
  service graph showed `user → frontend → cart → pricing`, about 5 requests a second each.
- The span metrics, the recording rules, `AIOpsServiceErrors` (cart and frontend, a minute after the break), the
  route to the analyzer with its token, all four collectors (no warnings: 103 changes, 1000 log lines, 21 traces, 10
  series), the recording, the download, the truth written by the scenario, the dashboard, the score.
- Bedrock through Pod Identity: 2,121 input and 211 output tokens for one diagnosis (once the pod had credentials).

**The three scenarios**

| Scenario               | Truth                   | Diagnosis                                      | Points                | What it showed                                                                                       |
| ---------------------- | ----------------------- | ---------------------------------------------- | --------------------- | ---------------------------------------------------------------------------------------------------- |
| bad-config cart (50 %) | cart, bad_configuration | cart, bad_configuration, 0.8, the rules        | 100                   | the whole loop works; the model had failed (no credentials) and the rules answered                   |
| bad-release pricing    | pricing, bad_release    | cart, errors, 0.95, the model (pricing second) | 5.8 (the rules: -9.2) | the two incidents ran into one alert group; the window and the logs belonged to the first            |
| oom cart (32Mi)        | cart, bad_configuration | none: no alert in 15 minutes                   | -                     | OOMKilled and CrashLoopBackOff were plain to see; the old pod kept serving, no alert was fast enough |

**What it found, and what was fixed**

| #   | Finding                                                                                                | Fix                                                                                                     | Where                        |
| --- | ------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------- | ---------------------------- |
| 1   | Tempo's chart failed on `jaeger: null` (its Service template reads the Jaeger receivers)               | the receivers stay (#14)                                                                                | here                         |
| 2   | The analyzer's pod started one second after its Pod Identity association and got no AWS credentials    | `pod-identity-role` waits 20 seconds after a new association                                            | template (#42), merged (#15) |
| 3   | A diagnosis by the rules after a failed model call was shown as "by the model"                         | `method` is the one that answered (`rules` after a fallback); the dashboard shows the fallback's reason | here                         |
| 4   | Loki's limit kept the oldest 1000 lines: an earlier incident's lines crowded out the new cause's       | the newest lines (`direction=backward`), sorted back into time order                                    | here                         |
| 5   | A new incident joining a still-firing alert group was anchored on the old first alert                  | only the group's new alerts (fingerprint + start) are analyzed, the window starts from them             | here                         |
| 6   | The second scenario started while the first one's alerts still fired                                   | the scenario waits until no general alert fires                                                         | here                         |
| 7   | `rollout undo`'s warning about `kubectl apply`, and UTC and local times mixed in the scenario's output | the warning dropped, local times shown (UTC stays in `truth.json`)                                      | here                         |
| 8   | An external chart was rendered only by Terraform, during an apply (how #1 got through)                 | `external-charts` CI job; Tempo and Beyla declared in their values files                                | template (#42), here         |
| 9   | No fast alert for a crash-looping or OOM-killed rollout (`KubePodCrashLooping` waits 15 minutes)       | `AIOpsContainerRestarting`, `AIOpsContainerOOMKilled`, unit-tested                                      | here                         |
| 10  | The teardown's wait for the load balancers printed `LoadBalancerNotFound`                              | the tags read one load balancer at a time                                                               | template (#42)               |
| 11  | `leftovers.sh` listed the upstream template's GitHub variables                                         | every `gh` call names the repository                                                                    | template (#42)               |

**Not fixed, on purpose:** the 30-minute window still reaches back into an earlier incident's changes and logs when
two incidents come close; #4 and #5 take the edge off it. How far back to look, and how the rules weigh a change that
is not the newest, are tuning questions for a real project's recorded incidents, not for three runs on a demo.

**What the test was not:** a measurement. Two recorded incidents (kept locally, not in git) say the loop works, not
how good the diagnosis is. That comes with the first project built on this template, with its own recordings, dev
and holdout.

## A flaky CI check, found by Dishpatch (2026-12-30)

`demo-image` failed once on a Dishpatch pull request that changed nothing near it: "the faulty image logs no error".
The error was in the logs. The check ran `docker logs ... | grep -q` under `set -o pipefail`: `grep -q` stops at the
first match, `docker logs` is still writing, it gets SIGPIPE, and the pipe's status becomes 141, so the check failed
although it had found what it looked for. It shows only when the output is long enough at that moment.

The fix: read the output into a variable first, then search it (`grep -q ... <<< "$logs"`). The same pattern was in
`analyzer-smoke-test.sh` twice (`curl ... | grep -q`, `docker logs ... | grep -q`): fixed there too.

## Two settings from Dishpatch's second live session (2026-12-30)

Dishpatch recorded seven incidents in a row under steady load. Two things in this template showed up:

| What happened                                                                                                                                                  | Why                                                                                                                                                  | The fix                                                                                                               |
| -------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------- |
| An incident started four minutes after the previous one was blamed on the previous one's errors ("errors in the api started before the incident").             | The analyzer collects from 30 minutes before the first alert (`-lookback`, its default); Terraform did not set it, so a finished incident was in it. | `aiops.analyzer_lookback`, optional, `10m` if left out, passed as `-lookback`. The guide says how to space incidents. |
| Tempo was OOMKilled after about 80 minutes of load; the analyzer got no traces for one incident (and diagnosed Tempo itself correctly: `tempo / memory_leak`). | `values/tempo.yaml` limited it to 1Gi.                                                                                                               | `aiops.tempo_memory_limit`, optional, `2Gi` if left out.                                                              |

Both are optional fields with defaults, so a project's existing `terraform.tfvars` keeps working after the merge. A
shorter lookback is not free: a slow cause that began more than 10 minutes before the first alert (a memory leak
filling up for an hour) is outside the window, but its metrics still show the trend inside it. The diagnosis quality
itself (the model blamed the caller instead of the failing callee in three of seven) is tuning, in the project that
has the recordings.

## The README round after Dishpatch's live session (2026-12-30)

The README got "When something goes wrong" (the AIOps layer's own cases: incidents too close together, Karpenter's
node emptying read as an incident, Tempo out of memory, no diagnosis; the platform's own are in the upstream README)
and "The twelve factors": the platform's table, the same as upstream's, and what the AIOps layer adds, the analyzer
as a twelve-factor app among them. No code changed.

## The first tuning, on Dishpatch's seven recordings (2026-12-31)

The live diagnoses of Dishpatch's seven incidents scored 21.0 on average, the rules alone 5.3, the naive method 17.3:
the rules ranked the caller first, and the model followed their ranking. What was wrong, all general:

| Found                                                                                                      | Fix                                                                                                   |
| ---------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------- |
| the logs named the services `api`, `payment-provider` (the container), the traces and alerts `dishpatch-*` | one name per service: logs joined to their span's service by `trace_id` and `span_id`, else by suffix |
| the payment provider's normal declines (402) were failed client spans: the api looked broken everywhere    | a 4xx answer is no fault (408 and 429 are)                                                            |
| a call to a provider that was down failed in the api's client span: the api was blamed                     | a call with no answer, or a 5xx, 499 or empty one, is the callee's; the deepest failing service wins  |
| the load generator's failed and slow requests made it a candidate                                          | an outside client's root span counts for no one                                                       |
| one slow request made a service "the slowest"                                                              | 2 seconds of own time at least; signals far from every alert count half                               |
| a circuit breaker's alert fires on the api, about the provider                                             | the `dependency` label                                                                                |
| `InfoInhibitor` alone made an incident                                                                     | `Watchdog` and `InfoInhibitor` are dropped                                                            |

The prompt got the call direction, outside clients and stale errors as rules, and the list of who calls whom. After:
the rules 55.1, the model 53.1, the right service first in all seven. Seven incidents are a small dev set; the next
live run's incidents, which the tuning has not seen, are the real test. Tests: `internal/pipeline/rules_test.go`,
each pattern cut down to the spans that decide it.

## The second tuning: the kind of problem (2026-12-31)

After the first tuning the right service was first everywhere, but the kind was mostly `errors`: the truth said
`unavailable`, `stuck_work`, `slow_processing`, `connection_leak`. The recordings had no worker metrics to tell these
apart, but two general signals were there:

- **The alert names.** People name alerts with the common words of operations (`DatabasePoolExhausted`,
  `DeliveriesFallingBehind`, `QueueMessagesOld`); split at the capitals, a short list of words maps to a category
  (guide 01, "Step 3"). An app that names its alerts that way gets the right kind for free.
- **The answers.** Calls that get no answer and 502/503/504 mean the service is not there (`unavailable`); 500s mean
  it is there and fails (`errors`).

The prompt now explains every category in one line and asks the model to keep the rules' guess unless the evidence
shows another kind. After: the rules 81.0, the model 81.0 (7 calls, under a tenth of a cent), the right service and
kind in all seven except two-faults' second fault, whose alert was in another alert group and so not in the recording.
The word list is general, but it was checked on seven incidents only: the next live run tells whether it holds.

## The fourth tuning, and the eight incidents the tuning had not seen (2026-12-31)

Dishpatch ran its remaining eight incidents live with the analyzer of the first three rounds: the right service came
first in all eight, the right kind in three, **44.0** on average (the naive method 39.3). Two patterns, each twice:

| Found                                                                                                         | Fix                                                                                                      |
| ------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| slow queries read as a connection leak: they hold their connections, the pool runs out, its alert fires       | slow database calls in the traces (5 or more, 1 in 20 at least, half a second or more) mean `slow_query` |
| both memory leaks blamed on `platform`: a pod's events no longer matched the service after round 1's renaming | a pod's events matched against the names as they came, then renamed                                      |
| a pool that runs out with fast queries, and no alert that says so (impatient-consumer)                        | the service's own error lines ("The connection pool has been exhausted") mean `connection_leak`          |
| `MemoryHigh` said nothing to the word list                                                                    | memory words: `memory_leak`                                                                              |
| the model chose `errors` where the rules said `connection_leak`                                               | the slow calls and the pool's error lines as evidence lines, so the model sees the reason                |

After: the rules and the model both **80.6** on those eight, 81.0 on the first seven, 100 on the examples. The one
left: a fast memory leak reads as `unavailable`, because the recordings hold no memory numbers per container. All
fifteen are dev data now; guide 09 tells the whole story, guide 00 and guide 08 were written for a reader who starts
from zero, guide 02 says how to use another model, and the README says what happens in production and what is
missing there (nobody is notified).

## One incident worked through, for someone new (2026-12-31)

Guides 00 to 09 explain each part, but a reader who starts from zero never sees the whole thing work on one case with
every number. Guide 10 does that with the hand-written example `shopfront-bad-release` (shareable, five minutes, no
cluster): first the six questions an engineer would ask and where each answer is, then the analyzer's snapshot, every
point of the ranking as the code counts it (cart 12.25, web 0.25), the evidence, the real prompt, the answer and the
score (rules 100, naive 43). A "Change it and see" table was run, not guessed: without the deploy history the answer
falls to `errors` (39), without the traces it stays right (100), with only the alerts it is `unknown` (48).

| Changed                   | Why                                                                                     |
| ------------------------- | --------------------------------------------------------------------------------------- |
| guide 10, new             | the whole pipeline on one case, by hand and by the code                                 |
| guide 00, "Reading order" | 10 right after 00 as the quickest way in; the platform's foundations and glossary first |
| `docs/README.md`, Stage 7 | the learning path had no AIOps stage                                                    |
| `docs/guides/README.md`   | the platform's new foundations, glossary and projects pages, and guide 10               |

The example is the template's own, so nothing of a recorded incident's truth is in the guide.
