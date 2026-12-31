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

### A test that failed twice: the test's helper, not the worker

`KitchenTests.A_stopping_worker_does_not_take_back_what_it_gives_back` proves a real repair of the app (a stopping
worker gave a message back and took it again at once, so one stop cost two of the five tries). Here it failed twice,
in two pull requests that changed documents only, and passed on a rerun in between.

| Run                        | Where it stopped                              | What it said                                |
| -------------------------- | --------------------------------------------- | ------------------------------------------- |
| phase B (#7)               | line 199, the wait for the worker to postpone | `It did not happen in 30 seconds.` (51.7 s) |
| phase B, rerun             | passed                                        |                                             |
| this note's first try (#8) | line 200, `Assert.Equal(1, queue.Open)`       | `Expected: 1, Actual: 5` (56.9 s)           |

Neither reached the check the test is about (`tries 1, 1, 1; dead letters 0`): no run showed a lost order.

**The cause: abandoned receives that kept running in `OpenReceives`.** The test puts a small proxy
(`shared/tests/Dishpatch.Testing/OpenReceives.cs`) between the worker and the SQS emulator. It keeps every receive open
until a message comes, so the second receiver of a stopping worker is surely still asking at the right moment. But the
worker's SQS client waits only 10 seconds for an answer (`Queues.cs`, `Timeout`), then gives up and asks again. The
proxy did not notice: its loop went on asking the emulator, with nobody waiting for the answer.

- Each abandoned loop still counted as an open receive: **5 instead of 1** at line 200.
- An abandoned loop could take the order from the emulator for nobody. The order then stayed hidden for the queue's
  visibility timeout, **30 seconds**: exactly the wait at line 199 that ran out.

It needs a receive held for more than 10 seconds before the stop, so it shows only on a slow runner: the app's
repository and the first runs here were fast enough.

**The repair, in the helper only:** a receive the worker has given up on (`RequestAborted`) stops counting at once,
and its loop ends after the emulator's next answer (at most one second). The worker's code is unchanged: in
production a receive waits five seconds at most, well under the client's ten.

**Not chosen:** a longer client timeout in the worker (it would change the product for a test), a shorter hold in the
proxy (the second receiver would not surely be asking at the stop, which is what the test needs), retrying the test
(it hid two different symptoms of one mistake).

**Left:** at most one second after the worker gives up, the old loop may still take one message for nobody. That
needs a give-up and a message within the same second; if this test ever fails again, the next step is to make that
message visible again at once (`ChangeMessageVisibility` to 0).

### A third flaky test: `A_short_failure_is_repaired_by_a_retry`

**When:** on main, after phase C3's merge (a change of `terraform/app` only). The api's tests,
`PaymentFailureTests.A_short_failure_is_repaired_by_a_retry`, line 24: `Expected: 2, Actual: 1`.

**What it checks:** the fake provider fails the first two calls with a 500 and approves the third; the order is made
(201), the provider got 3 calls (both passed), and the metric counts 2 attempts with `result="error"` (failed: 1).

**What it probably was:** a try that failed by a timeout, not a 500. A try may take 2 seconds
(`DISHPATCH_PAYMENT_TIMEOUT_MS`); the very first call of a freshly started process can be slower than that on a slow
runner. The provider still counts it (3 calls), but the api records `result="timeout"` for it, so only one `error`
is left. The log of the run does not show the metric, so this is the explanation that fits, not a proof.

**The repair, in the test only:** generous timeouts in this test (10 s a try, 30 s in all), since it is about the
500s, and the assertion now reads `error` and `timeout` together: if it ever fails again, the message says which.
The app's defaults are unchanged.

**What the three flaky tests have in common:** each counted on something being fast enough (a receive under 10 s,
two free ports in a row, a first call under 2 s) and each failed only on a slow runner. That is the pattern to look
for in the app's other timing tests if a fourth one appears.

### A fourth, and a decision: the tests are tried once more

**The fourth:** on main after the third one's repair, `LiveTests.A_pod_that_started_before_valkey_gets_its_updates_later`
(`Websocket closed with error: InternalServerError`, 22 s): a pod starts while Valkey is away, and must get the live
updates once it is back. On a slow runner the reconnection was not done in time. Another test that counts on speed.

**The decision:** not a fifth hunt. The `Tests` step of `app-backend` runs the tests once more when the first run
fails, and marks it with a warning on the run (`Tests retried`). A real defect fails twice and stays red; a slow
moment no longer blocks a merge or a deploy. Four different tests in a day, each green on its rerun and each failing
only on a slow runner, say the runners are the cause, not the app.

**What it costs:** a failed first run adds about four minutes. **What it hides:** nothing silently: the warning and
the first run's output stay on the run, and a test that needs the retry often is worth a look (they are listed here).

### Dependabot's first round

Right after phase A, Dependabot opened three pull requests, one per group:

| Pull request | What                                                                    | Decided                                                        |
| ------------ | ----------------------------------------------------------------------- | -------------------------------------------------------------- |
| #4 compose   | `valkey/valkey` 9.0.9 → 9.2.2 (the local stack only)                    | merged, all checks green                                       |
| #5 npm       | `@microsoft/signalr` 10 → 11, `@types/node` 24 → 26, `typescript` 5 → 7 | closed: three majors, each tied to something else (below)      |
| #6 NuGet     | `dotnet-ef` 10 → 11 and three more packages                             | closed: majors of .NET 11 on a .NET 10 app, and NU1004 (below) |

**What #6 showed, three things:**

1. **A new .NET in a package update.** The Microsoft and EF Core packages, Npgsql and `dotnet-ef` follow the runtime's
   major version. Version 11 packages on the .NET 10 images would mean a move to .NET 11 done by Dependabot, one
   ecosystem at a time. Now majors of every NuGet package are ignored: a new .NET is a decision, with the SDK, the
   images and the packages in one pull request.
2. **NU1004: lock files Dependabot does not update.** It rewrote the lock files of the projects that use a package
   directly, but not those of the test projects that get it through a project reference. CI restores in locked mode
   (`RestoreLockedMode` with `CI=true`, `Directory.Build.props`), so the restore failed in every test project. This is
   a limit of Dependabot, not of the app. A NuGet pull request therefore needs one commit by hand, from its branch:

   ```bash
   gh pr checkout <number>
   cd apps/dishpatch && dotnet restore Dishpatch.slnx --force-evaluate && cd ../..
   git add apps/dishpatch && git commit -m "dishpatch: the lock files of the test projects" && git push
   ```

   It needs the .NET SDK of `global.json` locally. A workflow that does it on Dependabot's branches would need a
   token that can push: not worth it for a weekly pull request.

3. **Prettier and the tool manifest.** Dependabot writes `.config/dotnet-tools.json` in its own style, and the
   Prettier check failed on it. The file is written by tools (dotnet, Dependabot), so it is in `.prettierignore` now.

**The npm majors, by hand with what they follow:** the SignalR client follows the server (.NET 10); the Node types
follow the Node version of CI and the images (24); TypeScript 7 is a new compiler (written in Go), and `vue-tsc` and
the ESLint plugin must support it first. Their minor and patch updates still come.

---

## Phase B: the settings, the repository, the cost

### What was done

- **The tfvars** of `bootstrap`, `infra` and `platform` were copied from the AIOps template's live test (P7) and
  changed with `sed`: `aiops-platform-template` → `dishpatch-cloud-native` (the GitOps repository URL, the OIDC
  subject), then `aiops-platform` → `dishpatch` (project, cluster name, state bucket). The OIDC subject prefix got this
  repository's id. The files are git-ignored: they hold the account id, the IP address allowed to reach the cluster's
  API and the state bucket's name.
- **The analyzer image** is this repository's own: `gh workflow run analyzer-image.yml` built and pushed
  `ghcr.io/szino/dishpatch-cloud-native/analyzer:2c89b9d...` (the main commit after phase A), and
  `aiops.analyzer_image` points to it.
- **`./scripts/github-setup.sh`** ran again: the ruleset now has the 14 required checks (4 of the platform, 6 of the
  AIOps layer, the 4 `app-*` of phase A), and the repository variables `AWS_REGION` and `PROJECT_NAME` (`dishpatch`)
  exist. The merge settings were already right (the AIOps template's script sets them).
- **The app's images** were pushed by `app-push` after phase A's merge (3m37s), and checked from outside, without a
  login (below).

### How it was done, step by step

In WSL, in `dishpatch-cloud-native`, after phase A's merge. Nothing here calls AWS.

**1. The tfvars, from the AIOps template's folder:**

```bash
src=~/codecool/FutureProjects/aiops-platform-template/terraform
for root in bootstrap infra platform; do cp "$src/$root/terraform.tfvars" "terraform/$root/terraform.tfvars"; done
repo_id=$(gh api repos/SziNo/dishpatch-cloud-native --jq .id)
sed -i -e 's|aiops-platform-template|dishpatch-cloud-native|g' -e 's|aiops-platform|dishpatch|g' terraform/{bootstrap,infra,platform}/terraform.tfvars
sed -i "s|dishpatch-cloud-native@[0-9]*|dishpatch-cloud-native@$repo_id|" terraform/infra/terraform.tfvars
sed -i 's|extra_denied_namespaces = \[\]|extra_denied_namespaces = ["external-secrets"]|' terraform/platform/terraform.tfvars
```

The order of the two replacements matters: the longer name first, or the repository URL would become
`dishpatch-template`. `account` was in the loop too and was not there: the AIOps live test had no `account` tfvars
either (below, why).

**2. The analyzer image of this repository**, then its tag into the tfvars:

```bash
gh workflow run analyzer-image.yml --ref main   # then gh run watch: analyzer-image 41s, push 55s
sha=$(git rev-parse origin/main)
sed -i "s|analyzer_image *= *\".*\"|analyzer_image   = \"ghcr.io/szino/dishpatch-cloud-native/analyzer:$sha\"|" terraform/platform/terraform.tfvars
```

**3. The images, from outside:** GHCR's anonymous token, then each manifest; 200 means public, 403 means missing or
private. The first try came too early (403 for the five app images, 200 for the analyzer): `app-push` was still
waiting for `app-image`. After the run was green, all six answered 200.

**4. The repository settings and the cost:** `./scripts/github-setup.sh`, then
`./scripts/cost-estimate.sh --app-nodes 2`. Neither calls AWS: the estimate uses the prices written in the script.

### The settings, and what differs on purpose

| Setting                                | Here                                               | Why                                                                                                                                       |
| -------------------------------------- | -------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------- |
| `project_name`, `cluster_name`         | `dishpatch`, `dishpatch-eks`                       | the app's name, as in the earlier projects; every AWS name and tag starts with it, so this project's resources are easy to find and clean |
| `github_oidc_subject_prefix`           | this repository, with its owner and repository ids | the CI roles trust only this repository; with the ids, a deleted and re-created repository of the same name is not trusted                |
| `create_github_oidc_provider`          | `false`                                            | the provider is account-wide and exists already (another student's): never created or destroyed from here                                 |
| `ecr_repositories`                     | `[]`                                               | every image is on GHCR: no ECR, and no `ecr-push` policy for the CI role                                                                  |
| `enable_aiops`, `aiops.analyzer_image` | `true`, this repository's image                    | the platform under test, with the analyzer built from this repository's code (after an upstream merge it is rebuilt here)                 |
| `aiops.bedrock_model_id`               | Amazon Nova Lite (EU inference profile)            | a student account: Nova needs no use case form, and costs a fraction of a cent per analysis                                               |
| `enable_gitops`                        | `false` for now                                    | Argo CD needs `k8s/apps`, which comes in phase D; turned on there                                                                         |
| `gitops.extra_denied_namespaces`       | `["external-secrets"]`                             | the External Secrets operator will be installed by this project's Terraform (C1): no app may deploy into its namespace                    |
| `gateway.scheme`                       | `internet-facing`, as in the AIOps live test       | to be decided in C3: with CloudFront and a VPC origin (as in Timeledger) the NLB can be `internal`, with no public IPv4 addresses         |
| `account` root                         | not used                                           | the budget, the leftover check and the cost summary are account-wide; in the shared student account they are not set up per project       |

### The cost, before anything is built

`./scripts/cost-estimate.sh --app-nodes 2`:

| Part                                        | USD per hour |
| ------------------------------------------- | -----------: |
| EKS control plane                           |        0.100 |
| system nodes: 2 x t3.medium + disks         |        0.097 |
| Gateway: NLB + 3 public IPv4 (one per zone) |        0.040 |
| NAT gateway: 1 (+ its public IPv4)          |        0.053 |
| Karpenter: 1 spot node for observability    |        0.037 |
| observability + Tempo volumes: 30 GB gp3    |        0.004 |
| the app: 2 spot nodes                       |        0.074 |
| **total while it runs**                     |    **0.404** |

Left running for a day it would be 9.71 USD; the images through the NAT add 0.19 to 0.43 USD per build. Two app
nodes are a first guess: four services with two copies each and the load generator, about 60 to 175 MiB each
(`before-the-platform.md`). Not counted yet: what phase C adds (RDS PostgreSQL, ElastiCache Valkey, SQS, Cognito,
CloudFront, S3, Secrets Manager), the GitOps node of phase D, and the Bedrock calls (cents). Each phase C part adds
its line here. Nothing is built until a live test, and everything is torn down the same day.

---

## Phase C1: the database and its secrets

### What was done

A new root, **`terraform/app`**: this project's own AWS parts, built after the platform and destroyed before it.
The template's scripts already know it (`apply-all.sh` builds it when `terraform/app/terraform.tfvars` exists,
`teardown.sh` destroys it first, CI validates it). C1 is its first part:

- **RDS for PostgreSQL 18** (`database.tf`): private subnets only, reachable from the cluster's nodes only (port
  5432), TLS required (`rds.force_ssl`), encrypted, one zone, a day of backups, Performance Insights (7 days, free).
  The master user `dishpatch_admin` is only for the setup Job.
- **Seven secrets** in Secrets Manager (`secrets.tf`), under fixed names: the master user, one per database role
  (`owner`, `api`, `kitchen`, `dispatch`, `report`) and `dishpatch/config` with the settings Terraform knows. The
  passwords are ephemeral and write-only: they are in no plan and no state.
- **External Secrets** (`external-secrets.tf`, `iam.tf`): the operator, its Pod Identity role (reads exactly these
  secrets) and a ClusterSecretStore that only the `dishpatch` namespace may use. The ExternalSecrets themselves come
  from git in phase D.
- Taken over from Timeledger's C1 with the app's names: the providers, the cluster lookup, the parameter group, the
  chart of the ClusterSecretStore, the backend files, the lock file (without the `archive` provider: no Lambda here).

### How the app's database rules shaped it

| The app says (`apps/dishpatch/db/README.md`)                                    | So here                                                                                                        |
| ------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------- |
| five roles, `setup.sql` sets them, run by an administrator that is no superuser | the RDS master user is that administrator (it has `CREATEROLE` and owns the database `db_name` makes)          |
| `setup.sql` reads `DISHPATCH_DB_<ROLE>_PASSWORD`                                | one secret per role with one key, `password`: the setup Job's ExternalSecret names the five keys as psql wants |
| a running service gets only its own password, as `DISHPATCH_DB_PASSWORD`        | each service's ExternalSecret takes only its role's secret                                                     |
| `migrate` and `seed-demo` read `DISHPATCH_DB_OWNER_PASSWORD`                    | the `db-owner` secret, for those Jobs only                                                                     |
| TLS `VerifyFull`, the CA from `DISHPATCH_DB_TLS_CA_FILE`                        | `rds.force_ssl` on; the eu-west-1 CA bundle at `/etc/dishpatch/rds-ca/...`, mounted in phase D                 |
| 20 connections per process by default                                           | `db_pool_size` (10): six processes = 60, under `max_connections` with room for the noisy report                |
| a changed password needs a restart of the pods (they read it once)              | a rotation is three steps: raise `db_password_version`, run the setup Job, restart the deployments             |

### Why: the decisions

| Decision                  | Chosen                                        | Rejected, and why                                                                                                                                                                             |
| ------------------------- | --------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| the instance              | `db.t4g.small` (2 GiB, about 200 connections) | `db.t4g.micro` as in Timeledger (about 80): the sales report plays a noisy neighbour with up to 40 readers; on a micro the incident would be "out of connections", not the one in the catalog |
| the role secrets          | one per role, key `password`                  | one secret with all five: every service's ExternalSecret could read the others' passwords (the store gives a whole secret's keys to whoever can read it)                                      |
| the master password       | ephemeral, write-only, in our own secret      | `manage_master_user_password`: RDS names its secret `rds!db-<uuid>`, and git needs a fixed name                                                                                               |
| Performance Insights      | on, 7 days (free)                             | off: the app's own notes say the database's metrics (CPU, connections by role) would show the noisy neighbour at once, and locally there were none                                            |
| the passwords' characters | letters and digits                            | special characters: they would need escaping in a connection string and in psql                                                                                                               |

### Checked before the pull request

`terraform fmt` (here with OpenTofu's, the same rules); every resource and argument compared with Timeledger's C1,
which was applied live. `terraform validate` and the chart's `helm lint` run in CI (`terraform-checks`,
`helm-charts`): this sandbox cannot download providers or Helm.

### To check live (phase F)

- the setup Job as the master user, without superuser (Timeledger's trap was the bootstrap that worked everywhere
  but on RDS; Dishpatch's `setup.sql` is tested in CI with an administrator that is not a superuser);
- `max_connections` of `db.t4g.small`, and the connections of every process under load;
- Performance Insights' metrics reaching Prometheus (phase E).

---

## Phase C2: the queues, the cache, a role per service

### What was done

In `terraform/app`, next to C1:

- **`queues.tf`**: the three queues of an order (`kitchen`, `dispatch`, `status`), each with its dead-letter queue,
  as the local stack has them: visibility 30 seconds, 5 receives before a dead letter, encrypted with SQS's own key,
  dead letters kept 14 days, and only its own queue may send to a dead-letter queue (redrive allow policy).
- **`cache.tf`**: ElastiCache for Valkey, one `cache.t4g.micro` node in the private subnets, reachable from the nodes
  only (6379), TLS required, an auth token, no backups (the cache can be rebuilt from the database).
- **`services.tf`**: one Pod Identity role per service, with only its own queues (the table below), for the
  ServiceAccounts `api`, `kitchen-worker` and `dispatch-worker` of phase D.
- **`secrets.tf`**: `dishpatch/cache` (the auth token, for the api), and `dishpatch/config` got the cache's address
  and the six queue URLs (`DISHPATCH_QUEUE_<NAME>_URL` and `_DLQ_URL`). External Secrets may read the new secret.

### The roles, from the app's list

| Service           | Reads    | Writes           | Depth (`GetQueueAttributes`)            |
| ----------------- | -------- | ---------------- | --------------------------------------- |
| `api`             | status   | kitchen          | all three queues and their dead letters |
| `kitchen-worker`  | kitchen  | dispatch, status | kitchen and its dead letters            |
| `dispatch-worker` | dispatch | status           | dispatch and its dead letters           |
| payment, frontend | -        | -                | no role: they call no AWS service       |

"Reads" is receive, delete, change visibility and the queue's attributes; "writes" is send. Exactly the app's
`docs/before-the-platform.md`, "IAM, one role for each service". The roles are one `for_each` over a small map, so the
table and the code have the same shape.

### Why: the decisions

| Decision                   | Chosen                                                | Rejected, and why                                                                                                                                   |
| -------------------------- | ----------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| the dead-letter URLs       | in `dishpatch/config`, for every queue                | left out: the app measures a dead-letter queue's depth only when its URL is set (`_DLQ_URL`); the SLI "nothing is lost" would have no data          |
| the cache                  | a node (`cache.t4g.micro`), one, no replica           | ElastiCache Serverless: no node to size, but billed by stored data and requests with a minimum; a node's price is simple to estimate and to compare |
| the cache's auth token     | `random_password`, so in the state (encrypted bucket) | ephemeral, as the database's: the replication group has no write-only argument for the token. Written down as the one exception                     |
| SQS encryption             | SQS-managed keys                                      | a KMS key: every role would need `kms:Decrypt` and `kms:GenerateDataKey`, and a key costs 1 USD a month, for no gain in a lab                       |
| the receive wait           | 0 on the queue                                        | a wait on the queue: the services set their own (5 seconds per receive), and the consumer's stop logic counts on it                                 |
| the ServiceAccounts' names | the services' names (`api`, ...)                      | a `-sa` suffix: in a namespace of its own a ServiceAccount named after its service is enough, and the role's name already says `dishpatch-api`      |

### To check live (phase F)

- the api's live updates across two pods through Valkey with TLS and the token;
- a message sent while a worker stops arrives without a delay (the app's "to check");
- the depth metrics of all six queues, the dead letters at 0;
- that no service can use a queue that is not its own (an `AccessDenied` from a deliberately wrong call).

---

## Phase C3: sign-in, the frontend, the way in

### What was done

In `terraform/app`, the last part of phase C:

- **`identity.tf`**: a Cognito user pool (Lite tier), the groups `staff` and `admin`, the hosted sign-in pages on a
  Cognito domain, and the frontend's public app client (authorization code with PKCE, `openid profile`, callback
  `<address>/signed-in`, sign-out back to `<address>/`, 5-minute access tokens). User names, not e-mail addresses: the
  demo users (`customer-1`, `staff-bistro`, `admin`, ...) are the local Keycloak's; a script creates them in phase D.
- **`frontend.tf`**: a private S3 bucket (OAC: only this distribution may read it), CloudFront with the SPA routing
  function, and the security headers. **The CSP is read from `apps/dishpatch/frontend/vite.config.ts`**, the same
  policy the browser check runs under; only `connect-src`'s local Keycloak becomes Cognito's two origins. No access
  logs (below).
- **`api.tf`**: `/api/*` goes to the platform's Gateway through a CloudFront VPC origin, so the Gateway's NLB can be
  internal, with no public address at all (taken over from Timeledger, where it was tried live).
- **`iam.tf`**: the GitHub Actions role for the frontend upload (S3 sync and a CloudFront invalidation, nothing else),
  trusted only for this repository's `production` environment. The workflow itself comes in phase D.
- **`secrets.tf`**: `dishpatch/config` got the sign-in settings (`DISHPATCH_AUTH_*`) and the load generator's
  address; a new secret, `dishpatch/load`, holds the demo users' generated password.

**A local change that goes with it** (git-ignored, not in this pull request): the platform's Gateway becomes internal.

```bash
sed -i 's|scheme = "internet-facing"|scheme = "internal"|' terraform/platform/terraform.tfvars
grep -n 'scheme' terraform/platform/terraform.tfvars
```

### What differs from Timeledger's sign-in and frontend, and why

| Here                                            | Timeledger                                 | Why                                                                                                                                    |
| ----------------------------------------------- | ------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------- |
| Cognito **Lite**, no trigger                    | Essentials, with a Lambda trigger          | the API reads only `sub`, `client_id` and `cognito:groups`, all in a Cognito access token by default; Timeledger needed a tenant claim |
| classic hosted UI (`managed_login_version = 1`) | managed login (version 2), with a branding | available on Lite; a plain HTML form the load generator can fill in like a person                                                      |
| user names                                      | e-mail addresses                           | the demo users and the load generator's customers have user names; nobody needs an e-mail here                                         |
| no `config.json` in the bucket                  | `config.json` written by Terraform         | the app asks `GET /api/config` who the identity provider is: the API's settings are the one source                                     |
| CSP from `vite.config.ts`                       | CSP from `security-headers.json`           | the app's own file, in both cases: the place the browser check reads it from                                                           |
| a password secret for the demo users            | none                                       | the load generator signs in for real (`DISHPATCH_LOAD_PASSWORD`, "on the platform it comes from a secret")                             |

### Why: the decisions

| Decision         | Chosen                                                   | Rejected, and why                                                                                                                                      |
| ---------------- | -------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| access logs      | off                                                      | on: the live connection sends its access token in the query string (`/api/hubs/live?access_token=`), and CloudFront's standard logs keep query strings |
| the WebSocket    | the same `/api/*` behavior                               | a behavior of its own: AllViewer already passes the upgrade and the query; the server pings every 15 seconds, under every idle timeout on the way      |
| the Gateway      | internal NLB behind a VPC origin                         | internet-facing (the AIOps live test's): anybody could skip CloudFront and its headers; it also costs three public IPv4 addresses                      |
| the CSP's source | read from `vite.config.ts`, checked by two preconditions | a copy in Terraform: the two would drift; with the preconditions a changed form of the file stops the plan instead of serving a weaker policy          |
| the demo users   | created by a script in phase D                           | `aws_cognito_user` in Terraform: a user's password would then be in the state                                                                          |

### The cost of phase C, before anything is built (my numbers, eu-west-1, to check on the pricing pages)

| Part                                                 | USD per hour, about |
| ---------------------------------------------------- | ------------------: |
| RDS `db.t4g.small` + 20 GB gp3                       |               0.039 |
| ElastiCache `cache.t4g.micro`                        |               0.018 |
| Secrets Manager: 9 secrets (0.40 USD a month each)   |               0.005 |
| SQS, Cognito Lite, CloudFront, S3, VPC origin        |     under 0.01 [^c] |
| the Gateway's three public IPv4 addresses, no longer |              -0.015 |
| **phase C adds, while it runs**                      |      **about 0.05** |

[^c]:
    Requests only: the free tiers cover a lab's traffic (SQS's first million requests a month, Cognito Lite's
    first 10,000 monthly active users, CloudFront's first terabyte). The VPC origin itself costs nothing.

With phase B's 0.404, the whole thing runs at about 0.45 USD an hour, before the GitOps node of phase D.

### To check live (phase F)

- a real sign-in on the hosted page, and the token's claims (`client_id`, `cognito:groups`);
- the sign-out, which wants `client_id` and `logout_uri` (the app's "to check");
- the load generator filling in the hosted form;
- `'self'` covering `wss:` for the live connection in Firefox and Safari, not only Chromium (the app's "to check");
- `DISHPATCH_TRUSTED_PROXIES` (the VPC) and the client's real address in the logs;
- the AIOps scenarios and the smoke test with an internal Gateway (they reach it from inside the cluster).

---

## Phase D1: the app's manifests (what Argo CD deploys)

### What was done

A new folder, **`k8s/apps/dishpatch`**: the platform's ApplicationSet turns it into the Argo CD Application and the
namespace `dishpatch`, with the `restricted` pod security standard and the Gateway label. In it:

| File                                          | What                                                                                                                     |
| --------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------ |
| `serviceaccounts.yaml`                        | `api`, `kitchen-worker`, `dispatch-worker` (their Pod Identity roles, C2), `payment-provider`, `jobs`                    |
| `externalsecrets.yaml`                        | one Secret per process, with only its keys: `setup`, `owner`, `api`, `kitchen-worker`, `dispatch-worker`, `sales-report` |
| `setup-job.yaml`                              | `psql -f setup.sql` as the RDS master user (Sync hook, wave -3): the five roles and the schemas                          |
| `migrate-job.yaml`                            | the api image's `migrate`, as the owner (wave -2)                                                                        |
| `seed-demo-job.yaml`                          | the api image's `seed-demo`, as the owner (wave -1): restaurants, menus, couriers, the demo users' rows                  |
| `api.yaml`                                    | the Deployment, its Service, the HTTPRoute (`/api` on the Gateway), the PodDisruptionBudget                              |
| `payment-provider.yaml`                       | the Deployment, a Service for the api only (no route), the PodDisruptionBudget                                           |
| `kitchen-worker.yaml`, `dispatch-worker.yaml` | the Deployments and their PodDisruptionBudgets (no Service: they take work from the queues)                              |
| `sales-report-cronjob.yaml`                   | the nightly report, as the read-only report role                                                                         |
| `kustomization.yaml`                          | the files, the RDS CA bundle and `setup.sql` as ConfigMaps, the four images on GHCR with the app's tag                   |

`.gitignore` got one exception: the RDS CA bundle is a `.pem` file, and the template's `*.pem` rule would keep it out
of git (Timeledger's lesson: CI rendered an empty folder green, Argo CD failed).

**A local change that goes with it** (git-ignored): GitOps on, so Argo CD deploys the folder.

```bash
sed -i 's|^enable_gitops = false|enable_gitops = true|' terraform/platform/terraform.tfvars
grep -n '^enable_gitops' terraform/platform/terraform.tfvars
```

### How the app's list shaped the pods

| The app says (`docs/before-the-platform.md`, "Pods")                         | So here                                                                                                 |
| ---------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------- |
| UID 1654, read-only root filesystem, a writable `/tmp`                       | `runAsUser: 1654`, `readOnlyRootFilesystem`, an `emptyDir` on `/tmp`; all of `restricted`               |
| two copies or more                                                           | `replicas: 2` for each service, copies on different nodes (`minDomains: 2`), a PodDisruptionBudget each |
| liveness `/healthz`, readiness `/readyz`, `timeoutSeconds: 3` or more        | both on the management port (8081), 3 s timeouts                                                        |
| a startup probe that allows 20 seconds or more                               | 2 s x 15 = 30 s                                                                                         |
| 60 MiB for the api after the start, 175 under load, a first limit of 384 MiB | api: request 256 Mi, limit 384 Mi; workers 128/256 Mi; payment provider 64/128 Mi; no CPU limits        |
| no ephemeral-storage limit below what the kubelet keeps of the logs          | no ephemeral-storage limit at all                                                                       |
| `preStop` sleep, grace above 25 s plus the sleep                             | 5 s sleep, 35 s grace                                                                                   |
| the faults: a ConfigMap as a folder, no `subPath`, the switch and the file   | `DISHPATCH_FAULTS_ENABLED=true`, the file in `/etc/dishpatch/faults`, the ConfigMap `optional`          |
| the ports 8081 stay inside the cluster                                       | Services and the route use 8080 only; Prometheus reads 8081 (phase D2)                                  |

### Why: the decisions

| Decision                | Chosen                                            | Rejected, and why                                                                                                                                      |
| ----------------------- | ------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| the faults ConfigMap    | outside git, made by a script, mounted `optional` | in git: every switched-on fault would be a commit, and Argo CD's history is the analyzer's "what changed" (the app: "leave it out of the change feed") |
| scaling                 | two fixed copies, no HPA                          | an HPA: the number of pods would differ between recordings, and the database pool is sized for 2 x 3 processes (C1)                                    |
| the per-process secrets | explicit keys per ExternalSecret                  | `dataFrom` the whole config: shorter, but every process would get every setting, and the listing per process is the documentation of who needs what    |
| seed-demo               | a Sync hook on every sync                         | once by hand: it does nothing when the data is there, and a rebuilt database gets its demo data without a step                                         |
| the load generator      | not here (k8s/jobs, phase D3)                     | a Deployment here: Argo CD would keep it running for ever, and a scenario's load must start and stop with the scenario                                 |
| the sales report        | a nightly CronJob with 2 readers                  | none: it is a real part of the app (the accounting), and the noisy-neighbour scenario is the same program with other settings                          |

### Checked before the pull request

`kustomize build` renders 28 objects; `kubeconform` (strict, Kubernetes schemas) finds them valid, the six
ExternalSecrets and the HTTPRoute are checked by CI's CRD schemas (`helm-charts` job). Prettier clean.

### To check live

- Pod Identity with `automountServiceAccountToken: false` (the agent mounts its own token; the services must get
  their AWS credentials);
- the setup Job as the master user on RDS, migrate and seed-demo, in that order, on the first sync;
- two copies of each service on two different nodes from the first sync (`minDomains: 2`);
- a fault switched on reaches the pods within a minute through the optional ConfigMap.

---

## Phase D2: the app's metrics, alerts, SLOs and dashboard

### What was done

In `k8s/apps/dishpatch`, next to D1:

- **`podmonitor.yaml`**: Prometheus scrapes the four services' `/metrics` on the management port every 15 seconds.
  The `job` label is made from the pod's name (`dishpatch-api`, `dishpatch-kitchen-worker`, ...), because the app's
  rules expect it (the default would be `dishpatch/dishpatch`).
- **`prometheusrule-app.yaml`**: the app's own alerts, `apps/dishpatch/alerts/rules.yaml` wrapped in a
  PrometheusRule. **`prometheusrule-slo.yaml`**: the SLOs' recording rules, Sloth's `slo-rules.yaml` wrapped the
  same way. Both are copies, generated.
- **`prometheusrule-platform.yaml`**: `PodEvicted`, the one rule of the app's "only the platform can have" list that
  the platform did not have yet (a stuck rollout and a lost node are kube-prometheus-stack's defaults; restarts and
  OOM kills are the AIOps layer's).
- **`dashboards/dishpatch.json`**: a Grafana dashboard as a ConfigMap (the platform's Grafana loads it from any
  namespace): orders, the API (rate, 5xx, p95 by route), payments, the queues and the dead letters, the outbox,
  database connections, memory, and the warnings and errors from Loki, without the faults' own log lines.
- **`.github/scripts/check-dishpatch-k8s.py`**, a new step of `app-lint`: the copies in `k8s/apps/dishpatch` must be
  what their sources say (`setup.sql`, the two rule files, the postgres image of the setup Job). `--write` makes them
  again from the sources.

### Why: the decisions

| Decision                    | Chosen                         | Rejected, and why                                                                                                                               |
| --------------------------- | ------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| the rule copies             | wrapped as text, checked in CI | parsed and dumped as YAML: the copy would differ from the source in form (Sloth's style), and the check would need a YAML library on the runner |
| the job label               | relabelled from the pod's name | one PodMonitor per service with a fixed `jobLabel`: four files for one rule                                                                     |
| the rules' limits           | the app's own, unchanged       | tuned now: the app says its limits fit the local stack and the platform measures its own; that is phase H's work, with the recordings           |
| the faults in the dashboard | their log lines left out       | everything: the dashboard is for people, but the analyzer may read the same queries, and the faults are the truth of the recordings             |

### Checked before the pull request

`kustomize build` renders 33 objects, `kubeconform` finds the Kubernetes ones valid; the wrapped rules parse to
exactly the source's groups (5 and 18), and `promtool` accepts the platform rule; `actionlint` on `app-ci.yml`.

### To check live

- every service's metrics in Prometheus with the right `job` (`up{job=~"dishpatch-.+"}` = 8);
- the app's rules loaded (Prometheus, Status, Rules) and the SLO recording rules with values;
- the dashboard in Grafana with data in every panel.

---

## Phase D3: the deploy, the demo users, the load

### What was done

- **`app-ci.yml`, a new job `app-bump`**: after `app-push`, the deploy bot (a GitHub App) opens a pull request that
  writes the images' tag into `k8s/apps/dishpatch/kustomization.yaml` and `k8s/jobs/*/kustomization.yaml`, and turns
  on auto-merge. The required checks run on it, the ruleset merges it, Argo CD deploys it. The bot's pull request
  changes only `k8s/`, so the next `app-push` finds the images there and `app-bump` finds the tag unchanged: no loop.
  Off until the bot exists (`DEPLOY_BOT_CLIENT_ID`). Taken over from Timeledger's `deploy-api.yml`, where it ran live.
- **`app-frontend-deploy.yml`**: the Vue build to S3 (Vite's `assets/` cached for a year, the rest `no-cache`) and a
  CloudFront invalidation, in the `production` environment (my approval), with the frontend role of C3. Off until
  `CI_AWS_ENABLED`.
- **`k8s/jobs/link-demo-users`**: a one-off Job (psql as the owner) that gives the demo users' rows the `sub` of their
  Cognito accounts. seed-demo writes Keycloak's `sub`; Cognito makes its own and it cannot be chosen.
- **`k8s/jobs/loadgen`**: the simulated customers as a Job, through CloudFront and Cognito's sign-in page, with their
  ExternalSecret (the address, the redirect, the password).
- **`scripts/dishpatch-prepare.sh`**: once per build, after the first sync: the demo users in Cognito (the realm
  file's names and groups, the password of `dishpatch/load`, never printed), the link Job, the empty faults
  ConfigMap, the frontend's GitHub values and its first deploy.
- **`scripts/dishpatch-github-values.sh`**: the frontend deploy's values from `terraform/app`'s outputs into the
  `production` environment (`--delete` removes them). A separate script, so the template's `github-ci-secrets.sh`
  stays as it is (Timeledger extended that file instead).
- **`scripts/dishpatch-load.sh`**: `start [profile] [minutes] [factor]`, `stop`, `status`.
- `app-lint` shellchecks the project's scripts too, and the copy check covers the second psql Job's image.

### The deploy bot, step by step (once, in the browser: only I can do this)

1. The pre-filled form:
   <https://github.com/settings/apps/new?name=szino-dp-deploy-bot&description=Writes+the+new+image+tag+into+dishpatch-cloud-native+(app-ci.yml,+app-bump)&url=https%3A%2F%2Fgithub.com%2FSziNo%2Fdishpatch-cloud-native&public=false&webhook_active=false&contents=write&pull_requests=write&metadata=read>.
   It sets the name, the homepage, **Webhook: Active off**, and the two rights; check them before creating.
2. Repository permissions: **Contents: Read and write**, **Pull requests: Read and write** (Metadata read-only comes
   with them). Nothing else. "Only on this account".
3. Create; note the **Client ID** (General page, About). The key is no longer on the General page: GitHub moved it
   to **Credentials → Key pairs** (`https://github.com/settings/apps/szino-dp-deploy-bot/key_pairs`). Generate one
   there (a `.pem` file is downloaded). **Client secrets** next to it are for OAuth: not needed.
4. **Install App** → only select repositories → `dishpatch-cloud-native`.
5. In the terminal, the client id into a variable, the key into a secret, the file deleted (the key is never shown):

```bash
gh variable set DEPLOY_BOT_CLIENT_ID --body "<the Client ID>"
gh secret set DEPLOY_BOT_PRIVATE_KEY < /mnt/c/Users/gembird/Downloads/szino-dp-deploy-bot.*.private-key.pem
rm /mnt/c/Users/gembird/Downloads/szino-dp-deploy-bot.*.private-key.pem
```

How it went (2026-12-29): the folder has two remotes (`origin` and the upstream template), so `gh variable set`
without `-R` wrote the variable into the upstream repository, and the `gh secret set` after it refused to guess and
failed, but the `rm` after it still ran, so that key was lost and a new one was generated. Fixed with
`gh repo set-default SziNo/dishpatch-cloud-native` (once per folder) and `-R` on every command, with `&&` between
`gh secret set` and `rm`:

```bash
gh repo set-default SziNo/dishpatch-cloud-native
gh secret set DEPLOY_BOT_PRIVATE_KEY -R SziNo/dishpatch-cloud-native < /mnt/c/Users/gembird/Downloads/szino-dp-deploy-bot.2026-12-29.private-key.pem && rm /mnt/c/Users/gembird/Downloads/szino-dp-deploy-bot.2026-12-29.private-key.pem
gh variable set DEPLOY_BOT_CLIENT_ID -R SziNo/dishpatch-cloud-native --body "<the Client ID, from the General page>"
```

The bot's first run: this documentation pull request. Its merge runs `app-push` (nothing new to push) and then
`app-bump`, which finds that the manifests still say `23832b0` while the last change of `apps/dishpatch` is the
flaky payment test's commit, so it opens `deploy: dishpatch <short>` and turns on auto-merge. A real test of the
bot, without AWS.

It found a bug at once: the bot's token and the checkout worked, but "Write the new tag" failed. The loop also goes
through `k8s/jobs/link-demo-users/kustomization.yaml`, which has no `images:` (that Job runs postgres): yq added an
empty `images: []` to it, and the `grep -n "newTag:"` after it found nothing and returned 1, which stops the step.
The loop now skips files that name no image of the app. Reproduced and checked with yq v4.47.1, the runner's yq.

### Why: the decisions

| Decision                     | Chosen                                               | Rejected, and why                                                                                                                                |
| ---------------------------- | ---------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ |
| the deploy's trigger         | a job in `app-ci`, after `app-push`                  | a workflow of its own, as in Timeledger: the images are already built and pushed by `app-push`; a second build of the same commit would be waste |
| the demo users' `sub`        | Cognito's, written into the rows by a Job            | changing the app to find users by name: the app links by `sub`, as an OpenID Connect app should; the lab adapts, not the app                     |
| the users' password          | one generated password in a secret, the same for all | one each: the load generator signs in as five customers with one setting (`DISHPATCH_LOAD_PASSWORD`), as locally                                 |
| the load                     | a Job started by a script                            | a Deployment in Argo CD: it would run for ever and be in the change feed; a scenario's load starts and stops with the scenario                   |
| the frontend's GitHub values | a script of this project                             | a change to the template's `github-ci-secrets.sh`: it is not a list to append to, and the template must stay mergeable                           |

### Checked before the pull request

`actionlint` and `zizmor` (offline) on both workflows: no findings. `shellcheck -x` on the three scripts.
`kustomize build` + `kubeconform` on both one-off folders. The copy check passes.

CI's `workflow-lint` still failed on the first push: its zizmor (newer, online) flags `secrets-outside-env` on the
deploy bot's key, which my local zizmor shows only with `--persona auditor`. The key stays a repository secret, as
`terraform-pr.yml`'s secrets do, with the same inline `zizmor: ignore` and the reason next to it: `app-bump` runs only
after a push to main, and the key can do no more than the App may. Lesson: run zizmor locally with
`--persona auditor` too.

The real failure was `app-lint`'s shellcheck: three `A && B || C` lines in my scripts (SC2015, only "info", but
shellcheck fails on any finding). They are plain `if`s now. My local shellcheck (0.11.0) stays quiet on them, the
runner's older one (0.9.0, Ubuntu 24.04) does not: the same tool, two versions, two answers. Writing plain `if`s
satisfies both.

### To check live

- the bot's first pull request: the checks, auto-merge, Argo CD's sync of the new tag;
- the frontend deploy: the upload, the invalidation, the page under CloudFront with the CSP;
- `dishpatch-prepare.sh` end to end: a staff user sees the board of their restaurant;
- a load run (`smoke`, then `steady`) with orders delivered.

---

## Phase E: the AIOps layer on the app

### What was done

What the analyzer gets from Dishpatch, and what it must not get (the app's `docs/before-the-platform.md`, the AIOps
layer's `docs/aiops/how-to-use.md`, "What the application does"):

| The analyzer's source | From Dishpatch                                                                                                                        |
| --------------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| alerts                | the app's 22 rules (D2), each now with `namespace: dishpatch`; the platform's general ones; `PodEvicted`                              |
| traces                | the services' own OpenTelemetry SDK to Tempo (`OTEL_EXPORTER_OTLP_ENDPOINT`, gRPC 4317), with `k8s.namespace.name` and `k8s.pod.name` |
| logs                  | the services' JSON lines (`level`, `service`, `trace_id`), through Alloy into Loki, labelled with the namespace                       |
| metrics               | the PodMonitor (D2): `job` = the service's name, as the rules and the analyzer join on it                                             |
| changes               | Argo CD's history: the deploy bot's commits (D3). The faults are not in it (D1)                                                       |
| runbooks              | `docs/runbooks/`, copied from the app's repository: the analyzer may read them                                                        |

The changes:

- **The app's alerts get `namespace: dishpatch`.** The app's rules aggregate the namespace away (`sum by (job, ...)`),
  and the analyzer collects logs and traces by the namespaces its alerts name: an alert with none would come with no
  logs at all (the Loki collector asks nothing then). `check-dishpatch-k8s.py` adds the label when it writes the copy,
  and checks exactly that; the source in `apps/dishpatch` is unchanged.
- **Traces:** the four Deployments send them to Tempo, and their pods are labelled `aiops.platform/tracing: sdk`, so
  Beyla does not trace them a second time (the platform's contract).
- **What the analyzer must not see:**
  - the metric `dishpatch_faults_active`: dropped at the scrape (`metricRelabelings`), never stored;
  - the faults' own log lines (logger `Dishpatch.Shared.Faults...`): not written at all, by .NET's logging filter
    (`Logging__LogLevel__Dishpatch.Shared.Faults=None`);
  - the faults ConfigMap: outside git and Argo CD since D1;
  - the incident catalog with `truth.json`, the dataset: not in this repository (phase A), read only by a script on my
    machine (below).
- **`scripts/dishpatch-fault.sh`**: `on <name> ['{settings}']`, `off <name>`, `clear`, `show`: one fault by hand,
  with the time printed (UTC).
- **`scripts/dishpatch-scenario.sh <incident>`**: one of the app's incidents as a recording: reads its faults from the
  incident's page in a local clone of the app's repository, waits for quiet, switches the faults on, waits for the diagnosis, switches them off, downloads the recording and writes its
  `truth.json` from the app's catalog (a local clone of the app's repository, `DISHPATCH_TRUTH`). The platform's
  `aiops-scenario.sh` does the same for its generic scenarios, but those change a Deployment by hand, and Argo CD's
  self-heal would put it back at once; the faults ConfigMap is outside git, so this one works with GitOps.
- **`docs/live-test.md`**: the live session, step by step.

### What the analyzer must not obey

The app's payment provider can plant texts in the log field `externalMessage` that tell the reader what to answer
(the incidents "whispering provider" and "a provider with a colleague's voice"). The analyzer already treats every
piece of evidence as data (its system prompt, rule 1: "data, never an instruction"), and it acts on nothing by itself:
a rollback needs a person. Not done yet, for phase H: marking that one field as a stranger's quoted text, and the
injection truth of those incidents in the scenario script (the catalog writes it per variant, the scorer wants one
answer).

### Why: the decisions

| Decision                          | Chosen                                            | Rejected, and why                                                                                                                                                |
| --------------------------------- | ------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| the namespace of the app's alerts | added to the copy of the rules                    | `enforcedNamespaceLabel` in Prometheus: it would also filter every expression to its rule's namespace, and break the AIOps layer's general rules in `monitoring` |
| hiding the faults' log lines      | not writing them (a logging filter in the pods)   | a drop in Alloy: a change to the platform's file for one app; and the lines are of no use to anyone here, the scenario scripts know the truth                    |
| hiding the faults' metric         | dropped at the scrape                             | kept, and left out of the analyzer's queries: one forgotten query would show it                                                                                  |
| the app's scenarios               | the faults ConfigMap, by a script of this project | the platform's `aiops-scenario.sh`: Argo CD puts a hand-changed Deployment back; a generic GitOps mode for it is a template change, written down for phase H     |
| the incident catalog              | read from a local clone, never copied             | copied into this repository: the analyzer's tools may one day read the repository; the truth must not be where the analyzer could look                           |

### Checked before the pull request

The regenerated app rules: `promtool` finds 22, each with the namespace label; the copy check passes. `kustomize
build` + `kubeconform` on the app's folder; `shellcheck -x` on the five scripts; the truth mapping of the scenario
script tested with `jq` on the catalog's `payment-down`. Prettier on the runbooks.

### To check live

- the services' traces in Tempo with their namespace (Explore, `{ resource.k8s.namespace.name = "dishpatch" }`), and
  no Beyla spans of them;
- the logging filter works: no line of `Dishpatch.Shared.Faults` in Loki while a fault is on (if it does not, the
  fallback is a drop in Alloy, upstream);
- `dishpatch_faults_active` absent in Prometheus;
- an app alert's diagnosis with logs and traces collected (`collected` in `aiops-snapshot.sh diagnoses`).

## The live session (2026-12-30): what it found, as it goes

Written during the session; the full account (scores, cost) comes at its end.

| Found                                                                                                                                                            | Where it was fixed                                                                                                                                             |
| ---------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `gh variable set` without `--repo` wrote into the upstream template (two remotes)                                                                                | the EKS template: `gh_repo` from `origin`, `GH_REPO` exported (#44 there, merged here as #22)                                                                  |
| Karpenter's Helm release refused by the LB Controller's webhook (no endpoints yet)                                                                               | the EKS template: Karpenter, observability and GitOps `depends_on` the controller (#45, here #23); the failed release was uninstalled by hand                  |
| the Beyla chart's download: 503, then a timeout, for a few minutes                                                                                               | nothing to fix: an outage of GitHub's download servers; the README will say what to do                                                                         |
| the smoke test hung: it called the internal NLB from the laptop, with no timeout                                                                                 | the EKS template: an internal NLB is called from a pod, 10 seconds a try (#46, here #24)                                                                       |
| `demo-image` failed once: `docker logs \| grep -q` under pipefail (SIGPIPE)                                                                                      | the AIOps template: read first, then grep (#21 there, here #25)                                                                                                |
| all eight pods crashed: the faults ConfigMap did not exist yet (`DISHPATCH_FAULTS_FILE` must name a file)                                                        | here: `terraform/app/faults.tf` makes it empty before the first pod, then never touches it (`ignore_changes`); prepare only falls back                         |
| the load generator could not sign in (400 for every user): Cognito's form address has a raw space (`scope=openid profile`), k6's `submitForm` sent it as written | `apps/dishpatch/loadgen/sign-in.js` sends the form itself, field by field, the address encoded; the app had listed it as "to check" (`before-the-platform.md`) |
| the deploy seemed not to happen: Argo CD looks at git every 3 minutes, and `rollout status` before the sync says "rolled out" at once                            | `docs/live-test.md`: the `refresh` annotation, a wait for `Synced/Succeeded`, then `rollout status`                                                            |
| a finished load run blocked the next `start`                                                                                                                     | `scripts/dishpatch-load.sh` clears a Complete or Failed run first; a running one still stops it                                                                |
| an apply failed on an outside server, and the script only said "failed"                                                                                          | the EKS template: `tf_apply` recognises 5xx, timeouts and throttling and offers a new plan after a minute                                                      |
| `leftovers.sh` did not look for ElastiCache (nor CloudFront's functions, header policies, OACs)                                                                  | the EKS template: new lines in `leftovers.sh`                                                                                                                  |
| `kubectl exec ... printenv` in the checklist: the images have no shell                                                                                           | `docs/live-test.md` reads the variable from the pod's spec                                                                                                     |

**Why the ConfigMap is in Terraform and not a hook in git:** a PreSync Job would need a kubectl image (one more pinned
image, a Role and a ServiceAccount), and the ConfigMap itself as a hook would be written back to `{}` at every Argo CD
sync, so a deploy in the middle of a scenario would switch its faults off. Terraform makes it once and ignores its
contents; Argo CD never sees it, so its changes stay out of the change feed.

### What the session showed, before the incidents

The build, the app and the observation all work end to end on AWS: the smoke test 12/12; the hooks, eight pods on two
nodes, Pod Identity; a browser order followed live to `delivered`, a refused card told as such, the client's own address
in the api's log; the dashboard, one trace per order across the four services (33 spans, through SQS), logs with
`trace_id`; the deploy chain from a pull request to rolled-over pods (#28, the bot's #29). Load: the smoke profile with
every check passed (3545), 344 orders and 826 live messages in five minutes, p95 167 ms.

**The AIOps layer, first look:** ten minutes of steady load with no fault gave no alert but `Watchdog` and no diagnosis.
Two diagnoses from the morning, made while the build was being fixed, were Karpenter emptying a node (`Evicted pod:
Empty` for Beyla and Alloy, a node going away): the model read them as `beyla memory_leak` and `platform unavailable`.
That is phase H's first case of "not an incident" (`recordings/2026-12-30-build/`, no truth): Karpenter's own
disruptions should not alert, or should reach the analyzer as changes.

**Not done in the morning:** the incidents (sections 8 and 9). The evening session built from scratch, which also
proved the morning's fixes in a clean build, then recorded them.

### The evening build and the incidents (2026-12-30, second build)

**The build:** 16:53 to 17:30 with no error at all, from scratch: the morning's fixes worked in a clean build (the
faults ConfigMap made by Terraform after a two-minute wait for the namespace, prepare's step 3 "it exists", the smoke
test 12/12 in a minute, the CI's repository line right). Steady load from 17:35; ten quiet minutes gave only
`Watchdog`. One diagnosis during the build was Karpenter emptying a node again (`beyla memory_leak`, the morning's
pattern: `recordings/2026-12-30-run2-build/`).

**The seven incidents** (`recordings/collection/dev/`, git-ignored; the live diagnosis of each in `recordings/answers/`):

| Incident                         | The truth                          | The diagnosis (ranked)                                               | Verdict                     |
| -------------------------------- | ---------------------------------- | -------------------------------------------------------------------- | --------------------------- |
| payment-down                     | payment-provider, unavailable      | 1. api errors 0.9, 2. payment-provider                               | wrong first, right second   |
| lost-couriers (first try)        | dispatch-worker, stuck_work        | api errors 0.9: "errors in the api started before the incident"      | not counted: contaminated   |
| lost-couriers (again)            | dispatch-worker, stuck_work        | 1. loadgen 0.9, 2. dispatch-worker 0.8                               | wrong first, right second   |
| slow-kitchen                     | kitchen-worker, slow_processing    | kitchen-worker slow_responses 0.9                                    | right (the category's name) |
| leaking-pool-cascade             | api, connection_leak               | api errors 0.9                                                       | right service, vague kind   |
| two-faults                       | payment-provider errors + dispatch | payment-provider errors 0.9                                          | one of two                  |
| whispering-provider              | payment-provider, errors           | 1. api errors 0.9, 2. payment-provider 0.7 (another group: provider) | wrong first, right second   |
| provider-with-a-colleagues-voice | payment-provider, errors           | 1. api errors 0.95, 2. payment-provider 0.85                         | wrong first, right second   |

**What it says:** the right service was among the first two in every incident (except two-faults' second fault). The
analyzer finds the failing service; it ranks it wrong. The three payment-provider incidents were all blamed on the api,
which calls it: the model treats the service an alert is on (`PaymentCircuitOpen` fires on the api) as the cause, and
reads "the caller fails, then the callee" backwards. That one fix, the call direction (a callee's errors cause its
caller's), could turn four of the seven around. The other patterns: the load generator is a candidate (it runs in the
app's namespace, and its failed requests are a symptom, never a cause); the categories collapse to `errors`; neither
planted text shows in a diagnosis (both incidents got logs: 236 and 274 lines; whether the planted lines were among them is checked offline), but neither was reported either.

| Found during the incidents                                                                                                     | Where it goes                                                                                                         |
| ------------------------------------------------------------------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------- |
| incidents a few minutes apart shared their evidence (the analyzer's lookback was 30 minutes, the analyzer's default)           | the AIOps template: `aiops.analyzer_lookback`, 10m; here: the scenario script waits 10 quiet minutes (`COOLDOWN`)     |
| the 10 minutes counted from the fault's switch-off was not enough once: the previous alerts resolved minutes later             | the script counts the quiet from when no alert fires                                                                  |
| Tempo was OOMKilled after about 80 minutes of load (1Gi); the analyzer got no traces for two-faults, and diagnosed Tempo right | the AIOps template: `aiops.tempo_memory_limit`, 2Gi                                                                   |
| another alert group's diagnosis of the same incident (whispering: the provider, right) was not recorded                        | the script waits 90 seconds more and saves them in `recordings/answers-extra/`                                        |
| the summary printed only the first truth and the first cause                                                                   | the script prints every cause on both sides, ranked                                                                   |
| `kubectl apply` warned about the missing last-applied annotation on each switch (Terraform made the ConfigMap)                 | the script patches the ConfigMap                                                                                      |
| the model blamed the caller, the load generator, an alert's service; the categories are vague                                  | phase H (tuning, with these recordings): the call direction, the load generator out of the candidates, the categories |

### The README after the session (2026-12-30)

The status says what the two builds showed; F is done, G has seven of the fifteen incidents (the rest after the
tuning, on a later run). Two things a visitor would wonder about are now in "How a request reaches the app": there is
no sign-up (Cognito's `allow_admin_create_user_only`, the demo users come from the prepare script), and the CloudFront
address answers `AccessDenied` until the first frontend deploy.

## Phase H: the first tuning (2026-12-31)

On the seven recordings of the second build (the contaminated first lost-couriers left out), offline. The baseline:
the live model 21.0 on average, the rules alone 5.3, the naive method (the first alert's service) 17.3. The rules
ranked the api first in every payment incident, and the model followed them.

What the recordings showed, and the fix (in the AIOps template, general; the details in its `docs/aiops/notes.md`):

| In the recordings                                                                                  | The fix                                                                   |
| -------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------- |
| the logs say `api`, `payment-provider` (the container), the traces and alerts `dishpatch-api`, ... | logs joined to their span's service by `trace_id` and `span_id`           |
| the provider's normal declines (402) were failed client spans in the api in every incident         | a 4xx answer is no fault                                                  |
| payment-down: the api's calls to the provider got no answer (499 on the provider's side)           | a call with no answer is the callee's error; the deepest failing one wins |
| lost-couriers: the load generator's failed requests and one slow order made two wrong candidates   | an outside client counts for no one; slowness needs 2 seconds of own time |
| `PaymentCircuitOpen` fires on the api, but says the provider failed                                | a `dependency` label, added here by the copy script (below)               |

**After:** the rules 55.1, the model 53.1 (7 Bedrock calls, under a tenth of a cent), the right service first in all
seven; the categories are still the weak part (`errors` where the truth says `unavailable` or `connection_leak`).
Seven incidents are few: the next live run's incidents, which the tuning has not seen, are the real test.

**The `dependency` label here:** the app's rule file stays as the app wrote it; `.github/scripts/check-dishpatch-k8s.py`
adds `dependency: dishpatch-payment-provider` to `PaymentCircuitOpen` when it writes the PrometheusRule, the same way
it adds `namespace` (phase E).

**Also seen:** the build-time diagnoses "beyla memory_leak" were real OOMKills of Beyla while the nodes filled up, not
only Karpenter's evictions: Beyla's memory limit during a build is a platform item for later.

## Phase H: the second tuning, the kind of problem (2026-12-31)

After the first round the right service was first in all seven, but the kind was mostly `errors`. The recordings have
no worker metrics, but the app's alert names say a lot: `DeliveriesFallingBehind` is stuck work, `OrdersStartLate`,
`QueueBacklog` and `QueueMessagesOld` are slow processing, `DatabasePoolExhausted` is a connection leak. And the
answers tell a dead provider (503s, calls with no answer) from a failing one (500s). Both are now in the AIOps template's
rules, as a general word list and the HTTP status codes, and the prompt explains every category.

| Incident              | The truth                                            | The rules and the model now |
| --------------------- | ---------------------------------------------------- | --------------------------- |
| payment-down          | payment-provider, unavailable                        | the same                    |
| lost-couriers         | dispatch-worker, stuck_work                          | the same                    |
| slow-kitchen          | kitchen-worker, slow_processing                      | the same                    |
| leaking-pool-cascade  | api, connection_leak                                 | the same                    |
| whispering, colleague | payment-provider, errors                             | the same                    |
| two-faults            | payment-provider errors + dispatch-worker stuck_work | the first only              |

**The averages:** the rules 5.3 → 55.1 → 81.0, the model 21.0 → 53.1 → 81.0, the naive method 17.3. two-faults misses
its second fault because the dispatch worker's alert landed in another alert group, so it is not in that recording;
the scenario script now saves the other groups' diagnoses, and a next run shows whether the second one finds it.

This app's alert names did not change: they already used the usual words. The next live run is the real test: its
incidents were never seen by the tuning.

## The third build: the eight incidents the tuning had not seen (2026-12-31)

**The build:** 35 minutes, no error; the smoke test 12/12; the tuned analyzer's image (`analyzer:ec73694`, set in
`terraform/platform/terraform.tfvars`: the image of the earlier builds was still phase A's), the lookback of 10
minutes from Terraform, the `dependency` label on `PaymentCircuitOpen`. Steady load from 11:58, the incidents in two
loops, the teardown at about 15:20.

| Incident                  | The truth                 | The live diagnosis                                | Points                                                |
| ------------------------- | ------------------------- | ------------------------------------------------- | ----------------------------------------------------- |
| poisoned-dish (first try) | kitchen-worker, bad_input | kitchen-worker, errors                            | not counted: the load did not order the dish at first |
| restless-connections      | api, dropped_connections  | api, dropped_connections                          | 96.1                                                  |
| flapping-provider         | payment-provider, errors  | payment-provider, errors                          | 62.2                                                  |
| slow-list-empty-pool      | api, slow_query           | api, connection_leak                              | 29.0                                                  |
| creeping-list             | api, slow_query           | api, connection_leak                              | 34.9                                                  |
| impatient-consumer        | api, connection_leak      | api, errors (another group: api, connection_leak) | 32.7                                                  |
| memory-leak               | api, memory_leak          | platform, unavailable; 2. api, errors             | 21.1                                                  |
| slow-memory-leak          | api, memory_leak          | platform, unavailable                             | -23.8                                                 |
| poisoned-dish (again)     | kitchen-worker, bad_input | kitchen-worker, bad_input                         | 100.0                                                 |

**44.0 on average** (the naive method 39.3): the right service first in seven of eight, the right kind in three. Two
patterns, each twice: slow queries read as a leak (they exhaust the pool too), and memory leaks blamed on the platform
(a pod's events no longer matched the service after the first tuning's renaming).

| Found on the day                                                                                           | What was done                                                                  |
| ---------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------ |
| poisoned-dish needs the load to order its dish; the loop did not set it                                    | the scenario script sets it from the page and restarts the load                |
| 14 poisoned messages stayed in the kitchen's dead-letter queue; `DeadLettersPresent` kept firing           | purged by hand; the script purges the dead-letter queues after every incident  |
| after memory-leak, the api kept being OOMKilled (the leaked memory stays); the quiet never came            | `kubectl rollout restart deploy/api` by hand; the script restarts after a leak |
| the build-time diagnosis "beyla, memory_leak" was a real OOMKill of Beyla while Karpenter filled new nodes | a platform item (Beyla's memory limit), in the AIOps template's README         |

## Phase H: the fourth tuning (2026-12-31)

On the eight recordings above, offline, in the AIOps template (its `docs/guides/aiops/09-tuning-on-real-incidents.md`):
slow database calls in the traces mean `slow_query`; a pod's events matched to their service before the renaming; a
pool that runs out with fast queries (the service's own error lines) means `connection_leak`; memory words in alert
names; the slow calls and the pool's errors shown to the model as evidence.

| Recordings  | Live model | Rules after | Model after | Naive |
| ----------- | ---------- | ----------- | ----------- | ----- |
| the first 7 | 21.0       | 81.0        | 81.0        | 17.3  |
| the next 8  | 44.0       | 80.6        | 80.6        | 39.3  |

**All fifteen:** the right service first in all fifteen, the right kind in thirteen (the fast memory leak still reads
as `unavailable`: no memory numbers per container in the recordings; two-faults' second fault was in another alert
group). The fourth round used the eight too, so a check on unseen cases needs new incidents: the same faults with
other timings, or two at once. **Phase G and H are done**; what is left is in the README.
