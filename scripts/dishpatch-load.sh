#!/usr/bin/env bash
# ==========================================================================================
# The simulated customers (k6, apps/dishpatch/loadgen) in the cluster, through CloudFront like real browsers: one
# run of a profile, as the one-off Job k8s/jobs/loadgen. The settings are the app's (apps/dishpatch/loadgen/README.md).
#
# Usage:  ./scripts/dishpatch-load.sh start [profile] [minutes] [factor]   # default: steady 60 1
#         ./scripts/dishpatch-load.sh stop                                  # ends a run early
#         ./scripts/dishpatch-load.sh status
# Profiles: smoke, steady, day (a whole day in DISHPATCH_LOAD_DAY_MINUTES, default an hour), ... (the README).
# The demo users must exist first: ./scripts/dishpatch-prepare.sh.
# DISHPATCH_LOAD_FAVOURITE_DISH=<dish id> before start: one order in five is for that dish (the incident
# "poisoned dish" wants it: its page in the app's repository names the dish).
# ==========================================================================================
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

NS="dishpatch"
require_tools kubectl

case "${1:-}" in
  start)
    profile="${2:-steady}"
    minutes="${3:-60}"
    factor="${4:-1}"
    [[ "$minutes" =~ ^[0-9]+$ ]] || fail "minutes must be a whole number: $minutes"
    # A finished run (Complete or Failed) stays as a Job until it is deleted: cleared here, its summary is in its log
    # until then. A run that is still going is not replaced (the live session, 2026-12-30: a finished smoke run blocked
    # the next start).
    if kubectl -n "$NS" get job loadgen > /dev/null 2>&1; then
      finished=$(kubectl -n "$NS" get job loadgen \
        -o jsonpath='{.status.conditions[?(@.status=="True")].type}' 2> /dev/null || true)
      case "$finished" in
        *Complete* | *Failed*)
          info "the last run has finished ($finished): its Job is deleted first"
          kubectl -n "$NS" delete job loadgen --wait=true > /dev/null
          ;;
        *) fail "a load run is still going: ./scripts/dishpatch-load.sh status, or stop it first" ;;
      esac
    fi
    log "Load: profile $profile, $minutes minutes, factor $factor"
    kubectl -n "$NS" create configmap loadgen-settings \
      --from-literal=DISHPATCH_LOAD_PROFILE="$profile" \
      --from-literal=DISHPATCH_LOAD_MINUTES="$minutes" \
      --from-literal=DISHPATCH_LOAD_FACTOR="$factor" \
      ${DISHPATCH_LOAD_FAVOURITE_DISH:+--from-literal=DISHPATCH_LOAD_FAVOURITE_DISH="$DISHPATCH_LOAD_FAVOURITE_DISH"} \
      --dry-run=client -o yaml | kubectl apply -f - > /dev/null
    kubectl apply -k "$REPO_ROOT/k8s/jobs/loadgen" > /dev/null
    info "started: kubectl -n $NS logs -f job/loadgen   (k6's summary comes at the end)"
    ;;
  stop)
    log "Stopping the load run"
    kubectl -n "$NS" delete job loadgen --ignore-not-found
    ;;
  status)
    kubectl -n "$NS" get job loadgen 2> /dev/null || info "no load run"
    ;;
  *)
    fail "usage: $0 start [profile] [minutes] [factor] | stop | status"
    ;;
esac
