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

### How it was done, step by step

In WSL, from `~/codecool/FutureProjects`, with `gh` logged in. The order matters: the repository first, then its
settings, then its first pull request, and only then the AIOps template's README, which links to it.

**1. The repository: a clone of the AIOps template, the template as `upstream`**

```bash
gh repo create SziNo/dishpatch-cloud-native --public \
  --description "Dishpatch on Amazon EKS with an AIOps layer: the AIOps platform's first real application, where its analyzer is measured and tuned"
git clone https://github.com/SziNo/aiops-platform-template.git dishpatch-cloud-native
cd dishpatch-cloud-native
git remote rename origin upstream                 # the template: where the platform's fixes come from
git remote set-url --push upstream DISABLE        # nothing can be pushed to the template from here by mistake
git remote add origin https://github.com/SziNo/dishpatch-cloud-native.git
git push -u origin main                           # the whole history: the EKS template's and the AIOps layer's
gh repo set-default SziNo/dishpatch-cloud-native  # two remotes: gh must know which one is this project
git remote -v
```

The name follows the earlier projects (`timeledger` → `timeledger-cloud-native`): the application's repository,
and the one that puts it on the platform.

**2. The repository's settings:** `./scripts/github-setup.sh`, the script that came with the template: secret
scanning and push protection, the Actions token read-only, squash merges (and merge commits, for the upstream merges),
the `protect-main` ruleset with every required check of the template (the platform's and the AIOps layer's), the
`production` environment. Its warning that `terraform/infra/terraform.tfvars` is missing is expected: the repository
variables are set in phase B, with the tfvars.

**3. The first pull request (`phase-0`):** the three files of this phase, from `dishpatch-p0.zip`:

| File                        | What it is                                                                                                          |
| --------------------------- | ------------------------------------------------------------------------------------------------------------------- |
| `README.md`                 | rewritten for the project: what it is, what it is built on (the chain of the two templates and the app), the phases |
| `docs/project-notes.md`     | this file: phase 0, the decision, what it starts from, the plan                                                     |
| `docs/project-questions.md` | the check questions of phase 0                                                                                      |

Nothing else changed: every platform file stays as the template has it.

**4. In the AIOps template (its own pull request, `readme-projects`):** its README got this project, mirroring the
EKS template's README: `## Projects built from this template` right after the status, with this repository's row
(what it is, what is tested on it, status in progress), and `## Built on` (the EKS template) right below it. The
EKS template's README already had that order (its projects, then `## Templates built on this template`): only the
AIOps one moved. This project is listed only there, not in the EKS template: it is made from the AIOps template.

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
