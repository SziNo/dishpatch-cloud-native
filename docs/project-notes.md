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

---

## Phase A: the application in `apps/dishpatch/`

### What was done

- **The application was copied** from [dishpatch](https://github.com/SziNo/dishpatch) at commit `592663b` (its last
  one, 2026-12-27), with `git archive` of `apps/`, into `apps/dishpatch/`: 305 files, the file modes kept. Nothing in
  it was changed. [app-history.md](app-history.md) records the copy and what was not copied.
- **`.github/workflows/app-ci.yml`**: the app's CI, its jobs renamed `app-*`: `app-backend`, `app-image`,
  `app-frontend`, `app-lint`, every path moved to `apps/dishpatch/`. These four are required checks. A new job,
  **`app-push`**, sends the images to GHCR after a merge to main (the app's repository only built them).
- **`.github/workflows/app-observability.yml`**: the app's observability check (one order in Tempo, Loki and
  Prometheus), after a merge that changes the app and by hand; not for pull requests.
- **`.github/scripts/check-apps-self-contained.py`**: the app's check that nothing in its folder points outside it,
  with the folder as an argument (the app is one level deeper here).
- **`.gitleaksignore`**: gitleaks scans the whole history, the templates' too, and found two made-up test values of
  the analyzer. Their fingerprints are listed, nothing else.
- **Appended to four platform files**, each under a `Dishpatch` heading at the end: `.github/dependabot.yml` (NuGet,
  npm, the Dockerfiles, the compose files), `.gitignore` (the .NET and test outputs, more key types), `.prettierignore`
  (the app's generated files), and one line in `scripts/github-setup.sh` (the four required checks).
- **`.gitattributes`**, new: LF everywhere, as in the app's repository.
- The README: the status, phase A, the layout (`apps/dishpatch/`), this file and the questions.

### How it was done, step by step

**1. The app's last commit, and a look at what it has.** The app's repository is frozen; its main is the commit to
copy:

```bash
git clone --depth 1 https://github.com/SziNo/dishpatch /tmp/dp
git -C /tmp/dp log -1 --format='%H %cd %s'   # 592663b... 2026-12-27 "The closing run of the whole dataset (#32)"
ls /tmp/dp/apps /tmp/dp/.github/workflows    # the services, the local stack, ci.yml and observability.yml
```

**2. The copy:** only what git tracks (no `bin/`, `obj/` or `node_modules/`), the modes kept:

```bash
mkdir -p apps/dishpatch
git -C /tmp/dp archive HEAD apps | tar -x --strip-components=1 -C apps/dishpatch
```

**3. Is every file tracked here?** This repository has its own ignore rules (`*.key`, `build/`, `secrets/`...): one of
them could hide an app file. Compared with the app's own list, after `git add`:

```bash
git -C /tmp/dp ls-tree -r --name-only HEAD apps | sed 's|^apps/|apps/dishpatch/|' | sort > /tmp/want.txt
git add apps/dishpatch && git ls-files apps/dishpatch | sort > /tmp/have.txt
comm -23 /tmp/want.txt /tmp/have.txt         # empty: 305 = 305
git ls-files -ci --exclude-standard          # empty: the new ignore rules hide no tracked file
```

**4. The CI**, from the app's `ci.yml`: the paths moved (`apps/` → `apps/dishpatch/`, the NuGet cache key, the copy
out of the repository with `--strip-components=1`), the jobs renamed, the checks that need files not copied left out
(below), and `app-push` added. The app's scripts needed no change: each finds its folder from its own path
(`$(dirname "$0")/..`).

**5. gitleaks on the whole history**, locally, before the CI does it:

```bash
gitleaks git . --redact --no-banner          # 2 findings: the analyzer's test values (a fake token, a fake JWT)
gitleaks git . --redact --no-banner -f json -r /tmp/gl.json   # their fingerprints, into .gitleaksignore
gitleaks git . --redact --no-banner          # no leaks found
```

**6. The checks that run here before the pull request:** the self-contained check (0 references outside, and a
planted `../../../` was caught), actionlint and zizmor on the two new workflows, shellcheck on the setup script,
Prettier on `apps/dishpatch`, `docs` and `.github`, the Dependabot file read as YAML.

**7. The pull request (`phase-a`)**, from `dishpatch-pa.zip`:

| File                                           | New or changed | What                                                             |
| ---------------------------------------------- | -------------- | ---------------------------------------------------------------- |
| `apps/dishpatch/` (305 files)                  | new            | the application, unchanged                                       |
| `.github/workflows/app-ci.yml`                 | new            | the four checks and the push to GHCR                             |
| `.github/workflows/app-observability.yml`      | new            | the observability check after a merge                            |
| `.github/scripts/check-apps-self-contained.py` | new            | the app's check, with the folder as an argument                  |
| `.gitleaksignore`, `.gitattributes`            | new            | the two test values; LF everywhere                               |
| `.github/dependabot.yml`                       | appended       | the app's four ecosystems                                        |
| `.gitignore`, `.prettierignore`                | appended       | the app's rules                                                  |
| `scripts/github-setup.sh`                      | one line       | `REQUIRED_CHECKS+=(app-backend app-image app-frontend app-lint)` |
| `docs/app-history.md`                          | new            | where the app came from                                          |
| `README.md`, `docs/project-*.md`               | changed        | phase A                                                          |

**8. After the merge:** `app-push` runs on main and pushes the images (the run's summary lists them), and
`./scripts/github-setup.sh` makes the four new checks required (phase B runs it, with the tfvars).

### Why: the decisions

| Decision                         | Chosen                                                          | Rejected, and why                                                                                                                                               |
| -------------------------------- | --------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| where the app goes               | `apps/dishpatch/`                                               | `apps/` itself, as in Timeledger: the AIOps layer's `apps/analyzer` and `apps/demo` are there, and the app's `build-images.sh` builds every `apps/*/Dockerfile` |
| how the app comes over           | `git archive` of one commit                                     | a copy of the folder (untracked builds too); a submodule (two repositories to keep in step, and the app's repository is frozen)                                 |
| the job names                    | `app-*`                                                         | the app's names: next to `analyzer-lint` and `terraform-checks`, a bare `lint` or `image` would be ambiguous                                                    |
| the platform files               | appended at their end, under a `Dishpatch` heading              | a separate setup script for the checks: `github-setup.sh` rewrites the whole ruleset each run, so a second script's checks would be dropped at the next run     |
| the images                       | GHCR, tagged with the last commit that changed `apps/dishpatch` | ECR (an AWS account and a CI role for something public anyway); the merge commit's SHA (a merge of only documents would push the same code under a new tag)     |
| the catalog and incident checks  | left out for now                                                | copied with their files: they read `docs/incidents`, `docs/runbooks` and `dataset/`, which the analyzer must not see or which come later (app-history.md)       |
| actionlint, zizmor in `app-lint` | left out                                                        | twice: `terraform-pr.yml`'s `workflow-lint` runs both on every workflow                                                                                         |
| the .NET SDK and Playwright      | updated by hand, not by Dependabot                              | two files must change together (`global.json` with the sdk image; the npm package with the browser image), and Dependabot opens one pull request per ecosystem  |
| PostgreSQL in the local stack    | major updates ignored                                           | a new major on its own: the platform's database is RDS for PostgreSQL 18                                                                                        |

**The phase 0 rule, made precise:** the platform's files are not rewritten or deleted here. Appending a block at the
end of four of them is the exception, because those files are lists the project must extend (the checks, the
ecosystems, the ignore rules), and no other file can extend them. At an upstream merge, a conflict can only come at
the end of these files, where keeping both sides is the answer.

### What the first pull request runs

The four app jobs run on GitHub's runners in this pull request: the same commands as in the app's repository, so the
first run here is the check that nothing was lost in the move. Not required yet (the ruleset learns them in phase B),
but the pull request waits for them all the same.
