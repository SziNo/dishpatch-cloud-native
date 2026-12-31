# Dishpatch, cloud native: check questions

Questions about each phase of this project, with answers. The platform's own questions are in
[docs/aiops/questions.md](aiops/questions.md) and the EKS template's guides.

## Phase 0: the repository

**0.1** The earlier projects were made with "Use this template". Why is this one a clone with the template as
`upstream`?

<details><summary>Answer</summary>

Because this project is where the AIOps platform is measured and tuned, so its fixes will come one after the other.
With the upstream link a fix is made once, in the template, and arrives here with `git merge upstream/main`. With
"Use this template" every fix would have to be copied by hand, and the two would drift apart.

</details>

**0.2** Why are the platform's docs (`docs/aiops/`, the guides) kept here, when the earlier projects removed them and
linked the template instead?

<details><summary>Answer</summary>

Because of the upstream merges: a file deleted here and changed in the template conflicts at every merge. Kept as
they come, they merge silently, and they always describe exactly the platform this project runs on. The project's
own story goes into new files, `docs/project-notes.md` and `docs/project-questions.md`.

</details>

**0.3** The holdout collection will not come from this project. Why?

<details><summary>Answer</summary>

The analyzer is tuned on this project's incidents. A holdout from the same application would share its services, its
logs and its failure modes, so a good score there could mean the analyzer learned Dishpatch, not incidents. A
holdout from another application (another project on the platform, or a public benchmark) tests what the platform
promises: that it works for any app.

</details>

## Phase A: the application in `apps/dishpatch/`

**A.1** Timeledger's app went straight into `apps/`. Why does Dishpatch go into `apps/dishpatch/`?

<details><summary>Answer</summary>

Because `apps/` is not empty here: the AIOps layer's analyzer and example workload are in `apps/analyzer` and
`apps/demo`. The app's root files (`compose.yaml`, `global.json`, `scripts/`) would mix with them, and its
`build-images.sh` builds an image of every `apps/*/Dockerfile`: it would build the analyzer and the demo too. One
level deeper, the app keeps its own folder, and its scripts work unchanged, because each finds its folder from its own
path.

</details>

**A.2** The image tag is the last commit that changed `apps/dishpatch`, not the merge commit. What does that give?

<details><summary>Answer</summary>

A merge that only changes documents or the platform pushes nothing new: the job sees that the images of that commit
already exist and stops. And a tag always names the code that is in the image, so a deploy in phase D changes the
tag only when the app changed. With the merge commit's SHA, the same code would get a new tag at every merge.

</details>

**A.3** Phase 0 said the platform's files are not edited here. Phase A appended to four of them. Why is that
acceptable, and why not a separate script for the required checks?

<details><summary>Answer</summary>

Those four files are lists the project has to extend: the required checks, Dependabot's ecosystems, the ignore rules.
A block appended at the end, under its own heading, changes no line of the template, so an upstream merge conflicts
only if the template also appends there, and then keeping both is the answer. A separate script would not work for the
checks: `github-setup.sh` writes the whole ruleset each time it runs, so it would drop any check another script added.

</details>

**A.4** Why does Dependabot not update the .NET SDK and Playwright here?

<details><summary>Answer</summary>

Each lives in two files that must change in the same pull request. The SDK is pinned in `global.json` with
`rollForward: disable` and in the sdk image of the five Dockerfiles: a new image alone fails the build. Playwright is
the npm package of the browser tests and the browser image that runs them: a new package with the old image fails the
browser check. Dependabot opens one pull request per ecosystem, so these two are updated by hand.

</details>

**A.5** Why were the incident catalog, the dataset and the runbooks not copied with the app?

<details><summary>Answer</summary>

The incident catalog (`docs/incidents`, with `truth.json`) and the dataset hold the known causes: what the analyzer is
scored against, and what it must never see. They stay in the app's repository until phase G decides where the truth of
the recordings lives. The runbooks may be read by the analyzer; they come in phase D with the app's alerts. The checks
that read these files come with them.

</details>

**A.6** Dependabot's NuGet pull request failed with NU1004 in the test projects only. Why there, and why is it fixed
by hand?

<details><summary>Answer</summary>

Dependabot rewrote the lock files of the projects that use the updated packages directly. The test projects get the
same packages through a project reference, so their lock files changed too, but Dependabot did not rewrite them. CI
restores in locked mode, which refuses any difference between a lock file and what the restore would choose: NU1004.
One `dotnet restore --force-evaluate` on the branch rewrites them all. Doing it in a workflow would need a token that
can push to Dependabot's branches, a bigger risk than one manual commit a week.

</details>

## Phase B: the settings

**B.1** The `sed` replaced `aiops-platform-template` before `aiops-platform`. What would the other order have done?

<details><summary>Answer</summary>

The shorter pattern is part of the longer one. Replaced first, it would turn `aiops-platform-template` into
`dishpatch-template`, and the second replacement would find nothing: the GitOps repository URL and the OIDC subject
would point to a repository that does not exist. The longer, more specific pattern goes first.

</details>

**B.2** The analyzer image could have been the AIOps template's (it is public). Why build one in this repository?

<details><summary>Answer</summary>

So the image is always the code of this repository. A fix of the analyzer is made in the template and arrives here
with an upstream merge; this repository's `analyzer-image` workflow then builds it, and the tfvars point to that
build. With the template's image, the cluster could run code this repository does not have yet, or no longer has.

</details>

**B.3** The image check gave 403 for the app's five images, then 200 a few minutes later. What does a 403 from GHCR
mean, and what was the cause here?

<details><summary>Answer</summary>

GHCR answers 403 to an anonymous request both for a package that does not exist and for one that is private, so the
answer alone cannot tell them apart. Here the images did not exist yet: `app-push` waits for the four checks of the
same run, and the check ran before they finished. Once the run was green, the same check answered 200: the packages
are public (linked to a public repository by their `org.opencontainers.image.source` label).

</details>

**B.4** Why is `enable_gitops` still `false`?

<details><summary>Answer</summary>

Argo CD deploys what is under `k8s/apps` in this repository, and that folder comes in phase D with the app's
manifests. Turned on before that, it would run on its own Karpenter node with nothing to deploy. It is turned on in
the phase that gives it something to do, and its node then goes into the cost.

</details>

## Phase C1: the database and its secrets

**C1.1** Why is every database role's password in its own secret, not all five in one?

<details><summary>Answer</summary>

Because External Secrets reads whole secrets: whoever may use a secret can take any of its keys. With one secret,
every service's ExternalSecret could name the other roles' passwords too. With one secret per role, the api's
ExternalSecret can only take `db-api`. The setup Job, which really needs all five, takes all five secrets.

</details>

**C1.2** Timeledger used `db.t4g.micro`. Why `db.t4g.small` here?

<details><summary>Answer</summary>

Dishpatch has more connections: three services with two copies each, plus migrate and an administrator, and the
sales report, which plays a noisy neighbour with up to 40 readers. A micro allows about 80 connections; the noisy
neighbour would then end in "too many connections", an incident the catalog does not describe. The small allows about
200, so the incident is the one it should be: a slow database for everyone.

</details>

**C1.3** The password of a role is changed in Secrets Manager. When does a running service use the new one?

<details><summary>Answer</summary>

Only after a restart. The services read the password once, at the start, and the open connections keep working, so
`/readyz` does not notice (the app measured it: its incident "rotated-password"). A rotation is therefore three
steps: raise `db_password_version` and apply, run the setup Job (it sets the new passwords in the database), and
restart the deployments.

</details>

## Phase C2: the queues, the cache, a role per service

**C2.1** Why does each queue's dead-letter URL go into the services' settings, when no service ever reads a dead
letter?

<details><summary>Answer</summary>

Because the services measure the depth of the dead-letter queues, and publish it as `dishpatch_queue_messages`. One
of the app's SLIs is "nothing is lost": the dead letters stay at 0. Without the `_DLQ_URL` settings the app does not
measure them, and that SLI, with its alert, would have no data at all.

</details>

**C2.2** The kitchen-worker's role may send to `dispatch` and `status`, but not to `kitchen`. What does that protect
against?

<details><summary>Answer</summary>

A bug or a compromised worker that sends messages it should not: for example orders back into the kitchen queue in a
loop. With least privilege the attempt fails with `AccessDenied`, visible in the logs, instead of quietly filling a
queue. Each role is exactly the app's own list of who reads and who writes what.

</details>

**C2.3** The database's passwords are ephemeral, the cache's auth token is not. Why the difference?

<details><summary>Answer</summary>

The database takes its master password through a write-only argument (`password_wo`), so Terraform can send it
without storing it. The ElastiCache replication group has no write-only argument for its auth token: whatever
Terraform gives it is saved in the state. So the token is a normal `random_password`, kept in the encrypted state
bucket, and the decision is written down instead of hidden.

</details>

## Phase C3: sign-in, the frontend, the way in

**C3.1** Timeledger needed Cognito Essentials and a Lambda trigger. Why is Lite enough here?

<details><summary>Answer</summary>

Timeledger's API needed a tenant id in the access token, and only a trigger with event version 2 (Essentials) can
write the access token. Dishpatch's API reads `sub`, `client_id` and `cognito:groups`, and a Cognito access token has
all three by default. With nothing to add, no trigger is needed, and Lite has the classic hosted pages the app needs.

</details>

**C3.2** Why are CloudFront's access logs off?

<details><summary>Answer</summary>

Because the live connection (`/api/hubs/live`, a WebSocket) carries the user's access token in the query string, and
CloudFront's standard logs keep the query string. Logs on would mean a file of valid tokens in a bucket. The app's
list for the platform says it plainly: the access logs must not store that query. The Gateway's and the services' own
logs still record every request, without the query.

</details>

**C3.3** The CSP is read from `vite.config.ts` with a regular expression. What stops a change of that file from
silently weakening the policy?

<details><summary>Answer</summary>

Two preconditions on the response headers policy. The first wants exactly eight directives: if the file's form
changes and the expression finds fewer, the plan stops. The second wants the local Keycloak's address in the file and
no `localhost` left in the result: if the local identity provider moved, `connect-src` would not get Cognito, so the
plan stops. A failed check is a red plan, not a weaker policy in production.

</details>

**C3.4** Why does the Gateway become internal in this phase, and what still reaches it?

<details><summary>Answer</summary>

With an internet-facing NLB anybody could call the Gateway directly and skip CloudFront, with its HTTPS and its
security headers. Internal, it has no public address at all. CloudFront reaches it through the VPC origin, from
inside the VPC; the pods (the smoke test, the AIOps scenarios, the load generator through CloudFront) are inside the
VPC anyway. It also saves the three public IPv4 addresses.

</details>

## Phase D1: the app's manifests

**D1.1** Every other part of the app is in git. Why is the faults ConfigMap not?

<details><summary>Answer</summary>

Because Argo CD's history is what the analyzer reads to answer "what changed before this incident?". A fault
switched on through git would be a commit right at the start of the incident: the analyzer would find the cause
without diagnosing anything, and the recordings would be worthless. So the ConfigMap is made and changed by scripts,
outside Argo CD, and the pods mount it as optional: without it there is no fault. The real deploys stay in the
history, because "what changed?" must be tested with them.

</details>

**D1.2** Why two fixed copies per service instead of an HPA?

<details><summary>Answer</summary>

The recordings compare incidents: an HPA would add pods during some of them and not others, so the same fault would
look different from run to run. The database pool is also sized for a known number of processes (C1: 6 x 10
connections). Two copies keep the app's rule (two or more) and a PodDisruptionBudget keeps one during a node drain.

</details>

**D1.3** The setup Job is a Sync hook in wave -3, not a PreSync hook. What would PreSync break?

<details><summary>Answer</summary>

PreSync hooks run before any resource of the sync, so on the very first sync the Secret `setup` would not exist yet:
it is made by an ExternalSecret in wave -4, which is a normal resource of the Sync phase. In the Sync phase the waves
are kept, so the ExternalSecrets come first, then setup, migrate and seed-demo, then the services.

</details>

## Phase D2: metrics, alerts, SLOs, dashboard

**D2.1** Why does the PodMonitor rewrite the `job` label?

<details><summary>Answer</summary>

The app's alert and SLO rules select their series with `job="dishpatch-api"` and similar. The Prometheus operator
names a PodMonitor's job `<namespace>/<name>` by default, so every rule would silently match nothing, and a silent rule
looks like a healthy system. The relabelling makes the job `dishpatch-` plus the pod's name label.

</details>

**D2.2** The rule files live twice. What keeps the copy from drifting?

<details><summary>Answer</summary>

`check-dishpatch-k8s.py` in `app-lint`: it wraps the source again and compares it with the copy, line by line, in
every pull request. A change of the app's rules without `--write` fails the check; so does an edit of the copy. The
same script checks the copy of `setup.sql` and that the setup Job's postgres image is the one in `compose.yaml`.

</details>

## Phase D3: the deploy, the demo users, the load

**D3.1** The bot's pull request is merged, and `app-ci` runs on main again. Why does that not start an endless loop
of deploy pull requests?

<details><summary>Answer</summary>

The bot changes only `k8s/`. On main, `app-push` takes the last commit that changed `apps/dishpatch`, which is the
same as before, finds its images in GHCR and pushes nothing; `app-bump` then writes the same tag, sees no change in
git and stops. A new deploy pull request needs a new change of the app.

</details>

**D3.2** Why does the lab need a Job to link the demo users, when locally it just works?

<details><summary>Answer</summary>

Locally, Keycloak's realm file gives each demo user a fixed `sub`, the same that seed-demo writes into the users
table, so staff-bistro's row with its restaurant matches the token. Cognito makes its own `sub` and it cannot be set.
The prepare script reads each new account's `sub` and the Job updates the matching row, so the staff keep their
restaurants and the app still links people by `sub`, as an OpenID Connect app should.

</details>

**D3.3** Why is a pull request opened by the bot, not by the workflow's own `GITHUB_TOKEN`?

<details><summary>Answer</summary>

A pull request made with `GITHUB_TOKEN` starts no workflow: GitHub's guard against loops. The required checks would
never run, and the ruleset would never let it merge. The GitHub App's token is a different identity, so its pull
request runs the checks like any other, and auto-merge finishes it.

</details>

## Phase E: the AIOps layer on the app

**E.1** Why does every app alert get a `namespace` label that the app's own rules do not have?

<details><summary>Answer</summary>

The app's rules add up their series by job and route, so the namespace label is gone from the result. The analyzer
decides where to look by the alerts: it asks Loki and Tempo for the namespaces they name. An alert without a
namespace would come with no logs at all, and the analyzer would judge from metrics alone. The copy of the rules gets
the label; the app's source stays as it is.

</details>

**E.2** The faults' metric and log lines are hidden from the analyzer. Why not simply tell the analyzer to ignore
them?

<details><summary>Answer</summary>

Because they are the answer key: a line saying "fault kitchen.slow is on" names the cause outright. If they are
stored, one query that forgets the exclusion is enough to leak them, and the recordings would measure nothing.
Never storing them (the metric dropped at the scrape, the log lines not written) leaves nothing to forget.

</details>

**E.3** Why can the platform's `aiops-scenario.sh` not break a Dishpatch Deployment, when it could break the demo's?

<details><summary>Answer</summary>

The demo ran without Argo CD. Dishpatch is deployed by Argo CD with self-heal: a Deployment changed by hand is put
back to what git says within seconds, so the scenario's new image or setting would vanish before an alert fires. The
app's faults come through a ConfigMap that is outside git, so they stay until the script switches them off. A deploy
scenario on Dishpatch has to be a commit, as a real deploy is.

</details>

## The live session (2026-12-30)

**L.1** Why does Terraform make the faults ConfigMap, and why does it ignore its contents afterwards?

<details><summary>Answer</summary>

The services stop at start when `DISHPATCH_FAULTS_FILE` names no file, so the ConfigMap must exist before the first
pod. It must stay out of git, or each scenario's switch would show in Argo CD's history, which the analyzer reads as
"what changed". Terraform makes it once, empty, before Argo CD starts the services, and `ignore_changes = [data]` lets
the scenario scripts write it without the next apply putting `{}` back.

</details>

**L.2** A Helm release failed in the middle of an apply, and the next run said the name was in use. Why, and what
fixes it?

<details><summary>Answer</summary>

The release was created in the cluster with a failed status, but Terraform did not save it in its state. The next plan
wants to create it again, and Helm refuses a name that is taken. `helm list -A -a` shows it, `terraform state list`
does not; `helm uninstall <name> -n <namespace>` removes it, then the apply creates it cleanly.

</details>

**L.3** Ten quiet minutes gave no diagnosis, yet two came in the morning with no fault on. What were they, and why
does it matter for the scores?

<details><summary>Answer</summary>

Karpenter emptied a node: it evicts the DaemonSet pods on it ("Evicted pod: Empty") and the node goes away, so the
platform's eviction and node alerts fired. Nothing was broken, but the model named a cause (`memory_leak`,
`unavailable`). A diagnosis of a healthy cluster is a false alarm a team would chase; phase H uses these two recordings
as "not an incident" cases, and the fix is either quieter rules for Karpenter's own disruptions or those disruptions
in the analyzer's change feed.

</details>

**L.4** Two incidents were started four minutes apart, and the second was blamed on the first one's service. Why, and
why does waiting until the alerts have resolved not fix it on its own?

<details><summary>Answer</summary>

The analyzer collects evidence from a fixed time before the first alert (`-lookback`, then 30 minutes). The first
incident's errors were inside that window, and the model read them as the beginning of the second. Resolved alerts do
not empty the window: the traces and logs stay in Tempo and Loki. The fix is a shorter window (10 minutes) and a pause
between incidents longer than the window, counted from when the last alert resolved.

</details>

**L.5** In three of the seven incidents the payment provider failed, and the diagnosis named the api first. What did
the model get backwards?

<details><summary>Answer</summary>

The call direction. The api calls the provider; when the provider fails, the api's calls fail too, and some alerts
about the provider fire on the api (`PaymentCircuitOpen`). The model took the service an alert sits on, and the first
service with errors in a trace, as the cause. A callee's errors cause its caller's, not the other way round: the trace's
parent-child links and the service graph show who calls whom, and phase H teaches the analyzer to use them.

</details>

**L.6** The analyzer named "tempo, memory_leak" in the middle of an app incident. Was that a false diagnosis?

<details><summary>Answer</summary>

No: Tempo really was OOMKilled (its limit was 1Gi, too small after more than an hour of load and incident traffic), in
its own alert group, so it got its own diagnosis, and it was right. It also explains why the incident running then got
no traces. The template now sets Tempo's memory limit from Terraform (`aiops.tempo_memory_limit`, 2Gi).

</details>

**L.7** On the last day poisoned-dish was recorded twice: first `errors`, then `bad_input`. Which one says something
about the analyzer?

<details><summary>Answer</summary>

Only the second. The first time, the load did not order the poisoned dish until it was restarted halfway, so the
dead letters' alert, the signal that says "bad input", fired two minutes after the recording had closed. The analyzer
answered right on what it had. A test that did not produce its symptoms measures the test, not the analyzer.

</details>

**L.8** After memory-leak was switched off, alerts kept coming and the next incident could not start. Why, and what
is the same in production?

<details><summary>Answer</summary>

Switching the fault off stops the leak, not its result: the memory already taken stays until the pods restart, so
they kept being OOMKilled. A person on call does the same first step the diagnosis names (`restart`). Poisoned
messages in a dead-letter queue are the same: they stay until someone removes them.

</details>

**L.9** The tuned analyzer scores 81 on all fifteen. What number would you quote, and why?

<details><summary>Answer</summary>

The 44 the eight unseen incidents scored live is the honest one for the analyzer as it was then; 81 is what the
tuned rules score on incidents they were tuned on. How the tuned analyzer does on new incidents is not measured yet.

</details>
