# App history: where the application came from

The application in `apps/dishpatch/` was not written in this repository. It was built first in its own repository,
[dishpatch](https://github.com/SziNo/dishpatch), and copied here in phase A unchanged.

## The third round of the experiment: the app was built by Claude Code

Feedback Insights and Timeledger asked whether Claude Code can build a production-grade application from a brief, on
its own. Dishpatch asked it a third time, with a new stack (.NET 10, Vue 3) and a special job: to be the system the
AIOps platform watches, so it had to be rich to observe and easy to break on purpose.

- **The brief:** [docs/project-brief.md](https://github.com/SziNo/dishpatch/blob/main/docs/project-brief.md) in the
  app's repository: what to build, the rules, what the platform will need, the lessons of the earlier projects.
- **How it worked:** Claude Code planned every phase; I reviewed each plan and merged every pull request myself,
  behind a ruleset with required checks.
- **The record of the experiment:**
  [docs/claude-code-log.md](https://github.com/SziNo/dishpatch/blob/main/docs/claude-code-log.md): per phase, what it
  did on its own, where it was unsure, what I corrected, what went wrong.
- **The split:** the app's repository is only the application and its local stack. Everything DevOps (the cloud,
  IAM, secrets, the deploy, the CDN, Dependabot's version updates) is built here, by hand.

## What the app is

Food ordering and delivery for a city: customers order from restaurants, a simulated provider takes the payment, the
kitchen prepares the order, a courier delivers it, and the customer follows every step live.

| Part          | Choice                                                                                                     |
| ------------- | ---------------------------------------------------------------------------------------------------------- |
| services      | .NET 10: `api` (REST and the SignalR hub), `payment-provider`, `kitchen-worker`, `dispatch-worker`         |
| data          | PostgreSQL 18 (five roles: owner, `api`, `kitchen`, `dispatch`, `report`), Valkey (cache, live updates)    |
| messages      | Amazon SQS (ElasticMQ locally): `kitchen`, `dispatch`, `status`, each with a dead-letter queue; an outbox  |
| sign-in       | any OpenID Connect provider: Keycloak locally, Cognito on the platform                                     |
| frontend      | Vue 3, TypeScript, Vite, Pinia, Vuetify; generated API types with a drift check                            |
| load          | k6 (`apps/dishpatch/loadgen`), with profiles (a steady load, a day's traffic)                              |
| observability | OpenTelemetry in every service: one trace per order across HTTP and the queues, metrics on 8081, JSON logs |
| faults        | switched on from a file (`apps/dishpatch/faults`) in every service; a release that is bad on purpose       |
| SLOs, catalog | `apps/dishpatch/catalog`: the services, their calls and owners, SLOs as code (Sloth makes the rules)       |
| alert rules   | `apps/dishpatch/alerts`: the app's own Prometheus rules, each with a runbook in the app's repository       |

## The copy

| What                 | Value                                                                                                                     |
| -------------------- | ------------------------------------------------------------------------------------------------------------------------- |
| from                 | `SziNo/dishpatch`, commit `592663b35757d3c7ff33f94c0e19401b1428301d` (2026-12-27, "The closing run of the whole dataset") |
| how                  | `git archive HEAD apps` into `apps/dishpatch/`: only what git tracks, the file modes kept (the scripts stay executable)   |
| files                | 305, every one tracked here (no ignore rule of this repository hides one)                                                 |
| changed in the copy  | nothing                                                                                                                   |
| the app's repository | frozen: its last phase is done. A fix to the app is made here, in `apps/dishpatch/`, from now on                          |

The app was made for this: its own CI built it from a copy of `apps/` alone, and a check failed on any file that
pointed outside it. Here the same check runs on `apps/dishpatch/` (`app-lint`).

## What was not copied, and why

| In the app's repository                 | Why it stays there (for now)                                                                                                                                |
| --------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `docs/incidents/` (with `truth.json`)   | the known causes of each incident: what the analyzer is scored against, and what it must never see. Phase G decides where the truth of the recordings lives |
| `dataset/` (the scorer, the scenarios)  | the offline dataset of the app's own incidents and its scorer. The platform has its own scorer; phase G compares them                                       |
| `docs/runbooks/`                        | the analyzer may read them. They come with the app's alerts in phase D                                                                                      |
| `docs/before-the-platform.md`           | what the platform must give the app: phases C1 to E work from it, with a link                                                                               |
| `docs/project-*.md`, the log, the brief | the app's own story                                                                                                                                         |
| `.github/` (CI)                         | rewritten here as `app-ci.yml` and `app-observability.yml` (phase A)                                                                                        |

## Changes since the copy

| Date       | File                                                   | Why                                                                                                                                                                                                                                        |
| ---------- | ------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 2026-12-29 | `shared/tests/Dishpatch.Testing/OpenReceives.cs`       | a test helper: a receive the worker gave up on kept running and took messages for nobody (project-notes.md, phase A)                                                                                                                       |
| 2026-12-29 | `api/tests/Dishpatch.Api.Tests/PaymentFailureTests.cs` | a test: generous payment timeouts in the retry test, and the timeouts counted in its assertion (project-notes.md, phase A)                                                                                                                 |
| 2026-12-30 | `loadgen/sign-in.js`                                   | the sign-in form sent field by field to its address with the spaces encoded: Cognito's hosted page has a raw space in it, k6's submitForm sent it as written, Cognito answered 400 (project-notes.md, the live session)                    |
| 2026-12-31 | `frontend/package.json` (overrides), its lock          | security fixes of build-time tools: `glob` 14.0.6 to 15.0.20 under js-beautify (four Dependabot alerts, fixed in 14.0.8 to 15.0.14), `minimatch` overrides 11.0.27 to 11.0.31 (as Dependabot's #34); tests, lint, typecheck and build pass |
