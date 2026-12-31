# The live session: Dishpatch on the platform, built, tested, recorded, torn down

One day, from an empty account to an empty account again. Everything that phases C1 to E wrote down as "to check
live" is here, in the order it can be checked: **build → the app works → it is observed → it is broken on purpose and
diagnosed → recorded → torn down**. Plan **5-6 hours**; the build costs about **0.45 USD an hour**
(`./scripts/cost-estimate.sh`), Bedrock a fraction of a cent per diagnosis.

Every command runs from the repository root, in **WSL**, unless it says otherwise. Tick each box; write down what
differs (it goes into `docs/project-notes.md`, "The live session"). Times: local (Budapest); the scripts print UTC
where a truth needs it.

## 0. Before (the evening before, or first thing)

- [ ] `git switch main && git pull --ff-only`: phases A to E merged.
- [ ] **The deploy bot exists** (once, in the browser: `docs/project-notes.md`, phase D3, "The deploy bot"):
      `gh variable list | grep DEPLOY_BOT_CLIENT_ID` and `gh secret list | grep DEPLOY_BOT_PRIVATE_KEY`.
- [ ] **The images exist and are public** (the app's five and the analyzer: HTTP 200 for each):
  ```bash
  app=$(git log -1 --format=%H origin/main -- apps/dishpatch)
  analyzer=$(grep -oE 'analyzer:[0-9a-f]{40}' terraform/platform/terraform.tfvars | cut -d: -f2)
  for name in api payment-provider kitchen-worker dispatch-worker loadgen analyzer; do
    tag=$app; [ "$name" = analyzer ] && tag=$analyzer
    token=$(curl -fsS "https://ghcr.io/token?scope=repository:szino/dishpatch-cloud-native/$name:pull" | jq -r .token)
    curl -s -o /dev/null -w "$name: %{http_code}\n" -H "Authorization: Bearer $token" \
      -H "Accept: application/vnd.oci.image.index.v1+json,application/vnd.oci.image.manifest.v1+json,application/vnd.docker.distribution.manifest.v2+json" \
      "https://ghcr.io/v2/szino/dishpatch-cloud-native/$name/manifests/$tag"
  done
  ```
- [ ] **The image tags in git are the newest:** `grep newTag k8s/apps/dishpatch/kustomization.yaml k8s/jobs/*/kustomization.yaml`
      shows `$app` (the deploy bot writes it after a merge; if not, it comes with the first bump of the session).
- [ ] **The app's repository, cloned locally** (its incident catalog and truth are read from there, never copied):
      `git -C ~/codecool/FutureProjects/dishpatch pull --ff-only` (or `git clone https://github.com/SziNo/dishpatch ~/codecool/FutureProjects/dishpatch`).
- [ ] AWS: `aws sts get-caller-identity` works with your profile.
- [ ] **The tfvars** (git-ignored, local):
  - `terraform/bootstrap`, `terraform/infra`: from phase B; your current IP in `public_access_cidrs`.
  - `terraform/platform/terraform.tfvars`:
    ```bash
    grep -nE '^(enable_[a-z]+|  scheme|  analyzer_image|  model_calls_per_hour|    for_duration)' terraform/platform/terraform.tfvars
    ```
    `enable_karpenter`, `enable_observability`, `enable_gitops`, `enable_aiops` all `true` (phase D1 turned GitOps
    on); `scheme = "internal"` (C3); `analyzer_image` this repository's; `model_calls_per_hour = 20`.
  - `terraform/app/terraform.tfvars` (new, phase C): from the example, with this project's values:
    ```bash
    cp terraform/app/terraform.tfvars.example terraform/app/terraform.tfvars
    prefix=$(grep -E '^github_oidc_subject_prefix' terraform/infra/terraform.tfvars | cut -d'"' -f2)
    sed -i -e 's|^project_name = .*|project_name = "dishpatch"|' -e 's|^owner .*|owner        = "szino"|' \
      -e 's|^cluster_name = .*|cluster_name = "dishpatch-eks"|' \
      -e "s|^github_oidc_subject_prefix = .*|github_oidc_subject_prefix = \"$prefix\"|" terraform/app/terraform.tfvars
    grep -E '^(project_name|owner|region|cluster_name|db_|cache_|github_)' terraform/app/terraform.tfvars
    ```
- [ ] `./scripts/cost-estimate.sh --app-nodes 2`: the hourly figure: ________ (+ about 0.05 for phase C's parts).

## 1. Build (about 40 minutes)

- [ ] `./scripts/apply-all.sh`: read each plan and approve it (a fresh build: nothing to change or destroy). Its
      GitHub CI question: **Y** (the frontend deploy needs `CI_AWS_ENABLED`). Started at: ________
      If an apply stops because a server outside did not answer (503 from a chart download, a timeout), the script
      says so and offers a new plan after a minute: check `helm list -A -a` for a half-made release first.
- [ ] `terraform -chdir=terraform/app output`: the database, the cache, the queues, the frontend URL, the user pool.
      The frontend URL answers `AccessDenied` until the frontend deploy below has put the files in the bucket: expected.
- [ ] `./scripts/smoke-test.sh`: the platform's own checks pass (about a minute); test 1 says "internal NLB, called
      from a pod".

## 2. GitOps deploys the app

- [ ] `kubectl -n argocd get applications`: `dishpatch` **Synced**, **Healthy** (a first sync may retry while the
      secrets appear: up to 20 minutes, the ApplicationSet's retry).
- [ ] The hooks ran in order, each `Complete`: `kubectl -n dishpatch get jobs` and
      `kubectl -n dishpatch logs job/setup | tail -5` (setup as the master user, no superuser: C1's trap),
      `job/migrate`, `job/seed-demo`.
- [ ] `kubectl -n dishpatch get pods -o wide`: 8 service pods `Running`, each service's two copies on two nodes, no
      restarts (`terraform/app` made the faults ConfigMap before them; on 2026-12-30 they crashed until the prepare).
- [ ] `kubectl -n dishpatch get externalsecrets`: six, all `SecretSynced`.
- [ ] Pod Identity with no mounted token (the images have no shell, so read it from the pod's spec):
      `kubectl -n dishpatch get pod -l app.kubernetes.io/name=api -o jsonpath='{.items[0].spec.containers[0].env[?(@.name=="AWS_CONTAINER_CREDENTIALS_FULL_URI")].value}'`
      prints a URL (the agent's), and the api reads its queue (no `AccessDenied` in `kubectl -n dishpatch logs deploy/api`).

## 3. Prepare the build

- [ ] `./scripts/dishpatch-prepare.sh`: the demo users in Cognito, `N rows linked`, the faults ConfigMap ("it exists"), the frontend's
      GitHub values. Approve the frontend deploy in GitHub (Actions, `app-frontend-deploy`, "Review deployments"),
      then `gh run watch`.
- [ ] The password for the browser (never in the chat):
      `aws secretsmanager get-secret-value --secret-id dishpatch/load --query SecretString --output text | jq -r .DISHPATCH_LOAD_PASSWORD`

## 4. The app works (the browser)

At the frontend URL (`terraform -chdir=terraform/app output -raw frontend_url`):

- [ ] The restaurant list loads; F12 → Console: **no CSP error** (the policy from `vite.config.ts`, C3).
- [ ] Sign in as `customer-1` on Cognito's hosted page; back on `/signed-in`, then the list.
- [ ] An order: a dish, the cart, pay (a test card), the order's page follows it **live** to `delivered` (about 3
      minutes at speed 1). F12 → Network → WS: `/api/hubs/live` stays open (`'self'` covers `wss:`).
- [ ] Sign out (Cognito's logout with `client_id` and `logout_uri`): back on the list, signed out.
- [ ] `staff-bistro`: the board of **its** restaurant (the link Job worked); accept an order, mark it ready.
- [ ] `admin`: restaurants, menus, users.
- [ ] (if there is time) the same in Firefox: the live connection under the CSP.
- [ ] The client's real address in the api's request log, not a node's (`DISHPATCH_TRUSTED_PROXIES`):
      `kubectl -n dishpatch logs deploy/api | grep '"path":"/api/orders' | tail -2`.

## 5. It is observed

`./scripts/ui.sh grafana` in a second terminal.

- [ ] Prometheus (Grafana → Explore → Prometheus): `up{job=~"dishpatch-.+"}` = 8 series, all `1`;
      `dishpatch_faults_active` gives **no data** (dropped at the scrape, E).
- [ ] The rules: `ALERTS{namespace="dishpatch"}` exists once something fires; Alerting → Alert rules lists the
      `dishpatch-*` groups; `slo:sli_error:ratio_rate5m` has values.
- [ ] Dashboards → **Dishpatch**: data in every panel after a few orders.
- [ ] Tempo: `{ resource.k8s.namespace.name = "dishpatch" }` finds traces; one order's trace goes through the api,
      the payment provider and both workers; Service Graph shows them. No second, Beyla-made copy of them.
- [ ] Loki: `{namespace="dishpatch"} | json | trace_id != ""` returns lines; a line's `trace_id` opens its trace.
- [ ] `kubectl -n aiops logs deploy/analyzer | head`: the `"live analysis"` line with every source `true`.

## 6. The deploy flow (one real change, about 20 minutes)

- [ ] A harmless change of the app (a comment in `apps/dishpatch/api/README.md` changes nothing in the images: change a
      log text or a test name instead, in a pull request). After the merge: `app-push` pushes the new tag, `app-bump`
      opens `deploy: dishpatch <sha>`, its checks pass, auto-merge merges it.
- [ ] Argo CD syncs it: the hooks run again (setup, migrate, seed-demo change nothing), the pods roll over one by one,
      the app keeps answering. Argo CD looks at git every 3 minutes; not to wait, and to know when it is done:
  ```bash
  kubectl -n argocd annotate application dishpatch argocd.argoproj.io/refresh=normal --overwrite
  until [ "$(kubectl -n argocd get application dishpatch -o jsonpath='{.status.sync.status}/{.status.operationState.phase}')" = "Synced/Succeeded" ]; do sleep 10; done
  kubectl -n dishpatch rollout status deploy --timeout=6m
  ```
      (`rollout status` before the sync says "rolled out" at once: the Deployments have not got the new tag yet.)
- [ ] The analyzer's change feed has the deploy: `./scripts/aiops-snapshot.sh diagnoses` of the next incident shows it
      in `changes`.

## 7. Load

- [ ] `./scripts/dishpatch-load.sh start smoke 5`, then `kubectl -n dishpatch logs -f job/loadgen`: k6's summary, no
      failed checks (the hosted sign-in form filled in by the load generator).
- [ ] **Quiet baseline** (2026-12-30: clean): `./scripts/dishpatch-load.sh start steady 15`, wait 10 minutes, then only
      `Watchdog` fires and no new diagnosis starts:
  ```bash
  am=$(kubectl -n monitoring get pod -l app.kubernetes.io/name=alertmanager -o name | head -1)
  kubectl -n monitoring exec "$am" -c alertmanager -- amtool alert query --alertmanager.url=http://localhost:9093 -o simple
  ./scripts/aiops-snapshot.sh diagnoses | jq -c '.[] | {at, causes: [.diagnosis.causes[]? | {service, category}]}'
  ```
- [ ] The load for the recordings: `./scripts/dishpatch-load.sh start steady 240` (four hours; stop it before the
      teardown; a finished run is cleared by `start` itself). Wait **10 minutes** before the first incident: the rules
      and the latency baselines need history.
- [ ] Diagnoses that came before any fault: look at them before they are counted. On 2026-12-30 two came from
      Karpenter emptying a node (`kubectl get events -A --field-selector reason=Evicted`: "Evicted pod: Empty"), read as
      `beyla memory_leak` and `platform unavailable` (kept in `recordings/2026-12-30-build/`, for phase H).

## 8. The recordings: the app's incidents

Each waits for quiet, then for 10 more quiet minutes (`COOLDOWN`, the analyzer's lookback), switches the incident's
faults on (from its page in the app's repository), waits for the diagnosis, switches them off, records it with its
truth (`recordings/`, git-ignored) and lists the other alert groups' diagnoses of the same incident. About 20 minutes
each. Write down the truths and the ranked diagnosis each prints: a right cause in second place is worth noting.

Why the cooldown (2026-12-30): with incidents a few minutes apart, the analyzer's evidence window (then 30 minutes
before the first alert) held the previous incident, and the model blamed the new one on its finished errors. Now the
window is 10 minutes (`aiops.analyzer_lookback`) and the script keeps the incidents further apart than that, counted
from when the last alert resolved, not from when the fault was switched off. Several in a row, unattended:

```bash
for i in slow-kitchen leaking-pool-cascade; do ./scripts/dishpatch-scenario.sh "$i" || break; done 2>&1 | tee -a recordings/run.log
```

All fifteen have run (2026-12-30: seven; 2026-12-31: eight; results in `docs/project-notes.md`). The script now
does what had to be done by hand on the last day:

- **poisoned-dish** wants the load to order its dish (one order in five): the script restarts the load with it
  (`LOAD_MINUTES`, default 120) before the quiet wait, which warms it up. On 2026-12-31 this was missing at first:
  no order of that dish, no fault, and the dead letters' alert came two minutes after the recording had closed.
- **After a fault is switched off**, its effects stay: the script purges the dead-letter queues (poisoned messages
  kept `DeadLettersPresent` firing, and the next incident's quiet never came) and restarts a service whose truth is a
  memory leak (its leaked memory stays, it keeps being OOMKilled). It needs the AWS CLI for the queues.
- **The memory leaks are slow:** `DIAGNOSIS_TIMEOUT=1800` for `memory-leak` and `slow-memory-leak`.

All of them in a row (about 4 hours), unattended:

```bash
log=recordings/run.log
for i in payment-down lost-couriers slow-kitchen restless-connections poisoned-dish leaking-pool-cascade \
  slow-list-empty-pool creeping-list two-faults flapping-provider impatient-consumer whispering-provider \
  provider-with-a-colleagues-voice memory-leak slow-memory-leak; do
  echo "===== $i $(date '+%H:%M')"; DIAGNOSIS_TIMEOUT=1800 ./scripts/dishpatch-scenario.sh "$i" || break
done 2>&1 | tee "$log"
grep -E '=====|truth:|diagnosis:|also:' "$log"
```

(`two-faults` needs its faults given: `'{ "payment.errors": { "enabled": true, "share": 0.5 }, "dispatch.stuck": { "enabled": true } }'`
as a second argument; run it on its own.) Before the teardown, `./scripts/aiops-snapshot.sh get-all recordings/<date>-all`
keeps every diagnosis of the run, the other alert groups' too.

While one runs, look once at:

- [ ] Loki during a fault: **no** line of the logger `Dishpatch.Shared.Faults` (`{namespace="dishpatch"} |= "Faults"`):
      the logging filter works (E). If there are lines: note it, the fallback is a drop in Alloy (upstream).
- [ ] The AIOps dashboard: the diagnosis row and its mark; `./scripts/aiops-snapshot.sh diagnoses | jq '.[0] | {method, warnings, collected}'`:
      no warnings, `collected` has logs and traces (the namespace label, E).

Not with the script (they need a commit, a release or the report), if there is time, by hand:

- [ ] **bad release**: a pull request that sets the api's `newTag` to `<sha>-0.2.0` in
      `k8s/apps/dishpatch/kustomization.yaml` (the release image of the same commit, pushed by `app-push`), merged;
      after the diagnosis, a pull request that sets it back. The truth by hand: the api, `bad_release`, the deploy is
      the cause. (Slow only with a past: the app's page says about 70,000 orders.)
- [ ] **noisy neighbour**: `kubectl -n dishpatch create job report-now --from=cronjob/sales-report`, with
      `DISHPATCH_REPORT_READERS=30` (edit the Job's env before it starts, or a copy of the CronJob); needs a past too.

## 9. Score what was recorded

- [ ] Live, as the diagnoses were:
      `cd apps/analyzer && go run ./cmd/analyzer score -in ../../recordings/collection -set dev -answers ../../recordings/answers; cd ../..`
- [ ] The rules alone, offline:
      `cd apps/analyzer && go run ./cmd/analyzer replay -in ../../recordings/collection -set dev -out /tmp/rules -method rules && go run ./cmd/analyzer score -in ../../recordings/collection -set dev -answers /tmp/rules; cd ../..`
- [ ] Averages: live ________ · rules ________

## 10. Teardown (about 20 minutes), the same day

- [ ] `./scripts/dishpatch-load.sh stop`
- [ ] `./scripts/teardown.sh` (the app root first: RDS, ElastiCache, CloudFront's VPC origin, then the platform).
- [ ] `./scripts/leftovers.sh`: nothing of this project (since 2026-12-30 it lists ElastiCache and CloudFront's
      functions, header policies and origin access controls too; SQS and Cognito it always did).
- [ ] `./scripts/dishpatch-github-values.sh --delete` (the frontend's values of this build).
- [ ] Ended at: ________ · hours × the hourly figure = about ________ USD. The recordings stay in `recordings/`.
- [ ] A long session (a build, four hours of load): consider `./scripts/cost-guardian.sh` before the build, so a
      forgotten cluster is noticed. On 2026-12-30 it was not installed (both builds were torn down the same day).
- [ ] The next day: Cost Explorer for the day.

## 11. Afterwards

- [ ] `docs/project-notes.md`: "The live session" with what worked, what did not, the fixes, the scores, the cost.
- [ ] Platform fixes go to the template first (the upstream rule), then come back with a merge.

## If something fails

| Where                        | Look at                                                                                                                              |
| ---------------------------- | ------------------------------------------------------------------------------------------------------------------------------------ |
| the app not Synced           | `kubectl -n argocd describe application dishpatch` (its conditions), the hook Job's log                                              |
| an ExternalSecret not synced | `kubectl -n dishpatch describe externalsecret <name>`: the secret's name or key; External Secrets' Pod Identity role (terraform/app) |
| setup fails                  | its log: a password, TLS (the CA bundle's path), or a right the master user lacks                                                    |
| a pod not ready              | `kubectl -n dishpatch describe pod`, its log: `/readyz` names the dependency (database, queue, cache)                                |
| the frontend shows nothing   | the bucket (the deploy ran?), the CSP in the console, `/api/config` through CloudFront                                               |
| sign-in fails                | the callback URL (CloudFront's domain + `/signed-in`), the app client, the groups claim in the token                                 |
| no alert in a scenario       | the load runs? the ConfigMap reached the pods (a minute)? Prometheus has the series?                                                 |
| a diagnosis with no logs     | the alert's `namespace` label (E), Loki's `{namespace="dishpatch"}`                                                                  |
