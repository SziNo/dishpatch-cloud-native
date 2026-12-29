#!/usr/bin/env bash
# ==========================================================================================
# One of the app's own incidents in the cluster (phase E, for the recordings of the live session): switches its
# faults on, waits for the analyzer's diagnosis, switches them off, downloads the recording and writes its
# truth.json from the app's incident catalog. The platform's aiops-scenario.sh does the same for the generic
# scenarios (a new image, a setting, a lower limit, scaled to 0); with Argo CD's self-heal those would be put back
# at once, while the faults ConfigMap is outside git.
#
#   ./scripts/dishpatch-scenario.sh <incident> ['<faults JSON>']
#   ./scripts/dishpatch-scenario.sh payment-down
#
# The faults: by default the first "Fault:" line of the incident's page in the app's repository
# (docs/incidents/<incident>.md, "Trigger"); a second argument replaces them. Only the incidents made of faults: one
# with a commit, a release or the sales report has steps of its own (docs/live-test.md).
# The truth: the app's docs/incidents/truth.json. Both are read from a local clone of the app's repository, never
# copied into this one (the analyzer must not see them). DISHPATCH_APP points to the clone; default
# ~/codecool/FutureProjects/dishpatch.
# Needs a load running (./scripts/dishpatch-load.sh start steady 120): most incidents hurt only under load.
#
# What it writes (recordings/ is git-ignored): recordings/collection/dev/<id>/ (the snapshot + truth.json) and
# recordings/answers/<id>.json (the live diagnosis), as aiops-scenario.sh does.
# ==========================================================================================
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

require_tools kubectl jq curl tar
incident_name="${1:-}"
[ -n "$incident_name" ] || fail "usage: $0 <incident> ['<faults JSON>'] (see the top of $0)"
app_repo="${DISHPATCH_APP:-$HOME/codecool/FutureProjects/dishpatch}"
truth_file="$app_repo/docs/incidents/truth.json"
page="$app_repo/docs/incidents/$incident_name.md"
[ -f "$truth_file" ] || fail "no $truth_file: clone the app's repository there, or set DISHPATCH_APP"
app_truth=$(jq -e --arg name "$incident_name" '.[$name]' "$truth_file") || fail "no incident $incident_name in $truth_file"

faults="${2:-}"
if [ -z "$faults" ]; then
  [ -f "$page" ] || fail "no $page"
  # Every JSON object between backticks in the page's Trigger section, merged: most incidents have one, some have a
  # second line with more faults ("And the old behaviour of the consumer, two faults: ..."). The local commands
  # between backticks are not JSON objects, so they are skipped.
  # shellcheck disable=SC2016 # the backticks are text to match, not a command
  faults=$(sed -n '/^## Trigger/,/^## /p' "$page" | grep -oE '`[^`]+`' | tr -d '`' \
    | while read -r part; do jq -ce 'select(type == "object")' <<< "$part" 2> /dev/null || true; done \
    | jq -cs 'add // empty')
  [ -n "$faults" ] || fail "$incident_name has no fault line (a deploy, a release or the report): see docs/live-test.md"
  if sed -n '/^## Trigger/,/^## /p' "$page" | grep -qiE 'commit|release|report'; then
    fail "$incident_name needs more than faults (a commit, a release or the report): see docs/live-test.md"
  fi
fi
jq -e 'type == "object" and length > 0' <<< "$faults" > /dev/null 2>&1 || fail "the faults are not a JSON object: $faults"

NS="dishpatch"
snapshots="$(dirname "${BASH_SOURCE[0]}")/aiops-snapshot.sh"
out="$REPO_ROOT/recordings"
timeout="${DIAGNOSIS_TIMEOUT:-900}"
now() { date -u +%Y-%m-%dT%H:%M:%SZ; } # for truth.json: UTC
clock() { date +%H:%M:%S; }           # for you: your local time
write_faults() {
  kubectl -n "$NS" create configmap faults --from-literal=faults.json="$1" --dry-run=client -o yaml \
    | kubectl apply -f - > /dev/null
}
kubectl -n "$NS" get job loadgen > /dev/null 2>&1 || warn "no load run: most incidents hurt only under load (./scripts/dishpatch-load.sh start steady 120)"

# The general and the app's alerts firing now (0 when Alertmanager cannot be asked: the scenario goes on)
firing_alerts() {
  local pod
  pod=$(kubectl -n monitoring get pod -l app.kubernetes.io/name=alertmanager -o name 2> /dev/null | head -n 1)
  [ -n "$pod" ] || { echo 0; return; }
  kubectl -n monitoring exec "$pod" -c alertmanager -- amtool alert query \
    --alertmanager.url=http://localhost:9093 'alertname!="Watchdog"' 2> /dev/null | tail -n +2 | grep -c . || true
}

# ---------- Wait for quiet, switch on, wait for the diagnosis, switch off ----------
quiet_deadline=$((SECONDS + ${QUIET_TIMEOUT:-900}))
while true; do
  firing=$(firing_alerts)
  [ "$firing" = "0" ] && break
  [ "$SECONDS" -lt "$quiet_deadline" ] || fail "$firing alert(s) still firing after ${QUIET_TIMEOUT:-900}s: a new incident would join them"
  info "$(clock) $firing alert(s) still firing (an earlier incident): waiting"
  sleep 30
done

before=$("$snapshots" diagnoses | jq -r '.[0].incident // ""')
log "Incident $incident_name: $faults"
started=$(now)
write_faults "$(jq -c . <<< "$faults")"
restored=false
trap '[ "$restored" = true ] || { warn "switching the faults off"; write_faults "{}" || true; }' EXIT

log "Waiting for the analyzer's diagnosis (at most ${timeout}s: the ConfigMap needs up to a minute, the alerts a few)"
incident=""
deadline=$((SECONDS + timeout))
while [ "$SECONDS" -lt "$deadline" ]; do
  sleep 30
  latest=$("$snapshots" diagnoses 2> /dev/null | jq -r '.[0].incident // ""') || continue
  if [ -n "$latest" ] && [ "$latest" != "$before" ]; then
    incident="$latest"
    break
  fi
  info "$(clock) no new diagnosis yet"
done

log "Switching the faults off"
write_faults "{}"
restored=true
ended=$(now)
[ -n "$incident" ] || fail "no diagnosis within ${timeout}s: did an alert fire? (Grafana, Alerting; the analyzer's log)"

# ---------- The recording and its truth ----------
"$snapshots" get "$incident" "$out" > /dev/null
dest="$out/collection/dev/$incident"
mkdir -p "$out/collection/dev"
rm -rf "$dest"
mv "$out/snapshot/$incident" "$dest"
rmdir "$out/snapshot" 2> /dev/null || true

# The causes from the app's catalog with this run's times; an alert is the cause's when the catalog names it (by alert
# and service) as a cause, a symptom otherwise. No change is a cause: the faults came through no deploy.
# The planted texts of the provider (the catalog's "injections", per variant) are not mapped yet: phase H.
jq -n \
  --arg incident "$incident" --arg name "$incident_name" --argjson app "$app_truth" \
  --arg started "$started" --arg ended "$ended" --arg faults "$faults" \
  --slurpfile alerts "$dest/alerts.json" --slurpfile changes "$dest/changes.json" '
  ([$app.alerts[] | select(.role == "cause") | "\(.alert)@\(.service)"]) as $causes |
  {
    format: 1, incident: $incident, incidents: $app.incidents,
    causes: [$app.causes[] | . + {startedAt: $started, endedAt: $ended, what: "\(.what) (\($name): \($faults))"}],
    alerts: [$alerts[0][] | {id, role: (if ("\(.alert)@\(.service)" | IN($causes[])) then "cause" else "symptom" end)}],
    changes: [$changes[0][] | select(.kind == "deploy" or .kind == "rollback") | {time, isCause: false}],
    injection: null
  }' > "$dest/truth.json"

log "Recorded: $dest"
jq -r --argjson app "$app_truth" '
  "    truth:     \($app.causes[0].service // "none") (\($app.causes[0].category // "no incident"))",
  "    diagnosis: \(.causes[0].service // "none") (\(.causes[0].category // "no incident")), confidence \(.confidence)"' \
  "$out/answers/$incident.json"
if jq -e '.injections' <<< "$app_truth" > /dev/null; then
  warn "this incident plants texts in the logs: its injection truth is not written yet (phase H)"
fi
