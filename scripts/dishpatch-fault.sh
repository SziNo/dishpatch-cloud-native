#!/usr/bin/env bash
# ==========================================================================================
# Switches one of the app's faults on or off in the cluster (phase E): it writes the faults ConfigMap, which is
# outside git on purpose (k8s/apps/dishpatch/kustomization.yaml says why). The pods read the file every 2 seconds;
# a changed ConfigMap reaches them within about a minute (the kubelet's sync).
# The names and their settings: apps/dishpatch/shared/README.md ("Faults") and Dishpatch.Shared/Faults/FaultCatalog.cs.
#
# Usage:  ./scripts/dishpatch-fault.sh on <name> ['{"share": 0.5}']   # the settings as JSON, optional
#         ./scripts/dishpatch-fault.sh off <name>
#         ./scripts/dishpatch-fault.sh clear                         # every fault off ({})
#         ./scripts/dishpatch-fault.sh show
# Example: ./scripts/dishpatch-fault.sh on payment.latency '{"delayMs": 1500}'
#
# The time each fault went on and off is printed (UTC): it is the truth of a recording, kept locally, never in git.
# ==========================================================================================
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

NS="dishpatch"
require_tools kubectl jq

current() {
  kubectl -n "$NS" get configmap faults -o jsonpath='{.data.faults\.json}' 2> /dev/null || echo '{}'
}

write() {
  # The file is read strictly by the app: written by jq, so it is always valid JSON.
  kubectl -n "$NS" create configmap faults --from-literal=faults.json="$1" --dry-run=client -o yaml \
    | kubectl apply -f - > /dev/null
}

case "${1:-}" in
  on)
    name="${2:-}"
    [ -n "$name" ] || fail "usage: $0 on <name> ['{settings}']"
    settings="${3:-{\}}"
    jq -e 'type == "object"' <<< "$settings" > /dev/null 2>&1 || fail "the settings are not a JSON object: $settings"
    next=$(jq -c --arg name "$name" --argjson settings "$settings" '.[$name] = ({enabled: true} + $settings)' <<< "$(current)")
    write "$next"
    log "ON  $name $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    info "$next"
    ;;
  off)
    name="${2:-}"
    [ -n "$name" ] || fail "usage: $0 off <name>"
    next=$(jq -c --arg name "$name" 'del(.[$name])' <<< "$(current)")
    write "$next"
    log "OFF $name $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    info "$next"
    ;;
  clear)
    write '{}'
    log "ALL OFF $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    ;;
  show)
    current | jq .
    ;;
  *)
    fail "usage: $0 on <name> ['{settings}'] | off <name> | clear | show"
    ;;
esac
