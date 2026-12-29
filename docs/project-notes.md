# Dishpatch, cloud native: project notes

What was built, why, and how, phase by phase. The platform's own story stays in its files
([docs/notes.md](notes.md) for the EKS platform, [docs/aiops/notes.md](aiops/notes.md) for the AIOps layer); this
file is the project's.

## Phase 0: the repository and the plan

### What was done

- The repository: `SziNo/dishpatch-cloud-native`, a clone of
  [aiops-platform-template](https://github.com/SziNo/aiops-platform-template) with its whole history, the template as
  the `upstream` remote (push disabled), public.
- The repository settings: `scripts/github-setup.sh` (the security features, the merge settings, the `protect-main`
  ruleset with the template's required checks, the `production` environment).
- This file, [project-questions.md](project-questions.md), and the README rewritten for the project.

### Why a clone with the upstream, not "Use this template"

The three projects of the EKS template were made with GitHub's "Use this template": one initial commit, no link back.
That fitted them: the platform was done when they started. Here the opposite is expected: this project is where the
AIOps platform is measured and tuned, so its fixes will come one after the other. With the template as `upstream`,
each fix is made in the template (where every project gets it) and arrives here with `git merge upstream/main` in a
pull request, as the AIOps template takes the EKS template's fixes.

What it asks in return:

- **The platform's files are not edited here,** and not deleted either (a file deleted here and changed in the
  template conflicts at every merge). The AIOps docs, the analyzer, the demo workload stay; they are part of the
  platform this project uses.
- **The project's own work goes into new files:** `apps/` (the application), `terraform/app/` (its AWS parts),
  `k8s/apps/`, `docs/project-*.md`. The README is the one shared file that differs: at a merge, ours is kept.
- **The upstream merges keep a merge commit** (`gh pr merge --merge`): the ruleset allows it for them.

### What it starts from

- **The application:** [dishpatch](https://github.com/SziNo/dishpatch), built in its own repository (phases A0-A11
  and B1-B9): .NET 10 services (the API with its SignalR hub, a simulated payment provider, the kitchen and dispatch
  workers), a Vue frontend, a k6 load generator, PostgreSQL, Valkey, SQS, any OpenID Connect provider; OpenTelemetry
  in every service, fault injection in every service, an incident catalog with runbooks, a list of what a platform
  must give it (`docs/before-the-platform.md`). It is copied into `apps/` in phase A, at a pinned commit.
- **The platform:** the AIOps template as of its live test (P7, 2026-12-29): every part tried end to end once, the
  eleven findings fixed, not yet measured on a real application. That measurement is this project's.

### The plan

| Phase | What                                                                                                                                  | Why here                                                                                                                     |
| ----- | ------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| A     | the app in `apps/` at a pinned commit, its CI (.NET, the frontend), images on GHCR, Dependabot, the required checks                   | the code first, built and tested on every pull request, before any AWS part depends on it                                    |
| B     | the tfvars, the repository settings, the cost estimate                                                                                | what it will cost an hour is known before anything is built                                                                  |
| C1    | RDS for PostgreSQL 18 (TLS), the roles of the setup SQL, the secrets (Secrets Manager, External Secrets)                              | the database first: everything else needs it                                                                                 |
| C2    | SQS with dead letters, Valkey, one Pod Identity role per service with only its queues                                                 | the message flow of an order; the roles follow `before-the-platform.md`                                                      |
| C3    | Cognito, the frontend on S3 behind CloudFront, the VPC origin to the Gateway                                                          | the browser's path; the same shape as the earlier projects                                                                   |
| D     | the manifests, Argo CD and the deploy bot, the app's alerts, SLOs, runbooks and dashboard                                             | deployed the way a real team would, so a deploy is a change the analyzer sees with its commit                                |
| E     | the app's OpenTelemetry traces into Tempo (the SDK label), its alerts routed to the analyzer, the "must not see / must not obey" list | the platform's zero-code path and the app's own instrumentation side by side; the prompt-injection rules made concrete       |
| F     | the first live test: an order from the browser to delivery, on the platform                                                           | the app works before it is broken on purpose                                                                                 |
| G     | recordings: the platform's scenarios and the app's own faults (the incident catalog), each with its truth                             | real incidents with known causes: a dev collection here; the holdout from elsewhere (another project, or a public benchmark) |
| H     | tuning on dev only, each fix made in the template and merged back, the holdout scored once                                            | measured, not guessed; the holdout stays unseen until the end                                                                |
| I     | the last live run, the READMEs; done                                                                                                  |                                                                                                                              |

**What the AIOps live test already said** (its notes, "Phase 7"): two incidents close together must not run into one
window; the container alerts must catch a rollout that hurts nobody yet; the model must be watched for confident
wrong answers. Each of these is checked again here, on a real application, in phases F to H.

**Cost:** a phase is built, tried and torn down the same day, as before. The estimate comes in phase B, before
anything is built.
