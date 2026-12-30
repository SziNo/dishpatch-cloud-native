#!/usr/bin/env bash
# Smoke test of the analyzer's image: it starts, answers its health check, refuses a request without the token,
# takes an Alertmanager notification with it, and stops cleanly on SIGTERM (what the kubelet sends).
# Usage: .github/scripts/analyzer-smoke-test.sh <image>
set -euo pipefail

image="${1:?usage: $0 <image>}"
token="smoke-test-token-0123456789"
name="analyzer-smoke-$$"

docker run -d --name "$name" -p 127.0.0.1:18080:8080 -e "ANALYZER_WEBHOOK_TOKEN=$token" \
  --read-only --cap-drop ALL --security-opt no-new-privileges "$image" > /dev/null
trap 'docker rm -f "$name" > /dev/null 2>&1 || true' EXIT

for _ in $(seq 1 20); do
  curl -fsS http://127.0.0.1:18080/healthz > /dev/null 2>&1 && break
  sleep 0.5
done
curl -fsS http://127.0.0.1:18080/healthz

notification='{"version":"4","status":"firing","groupLabels":{"namespace":"shop"},"alerts":[{"status":"firing","labels":{"alertname":"AIOpsServiceErrors","service":"cart"},"startsAt":"2026-12-28T10:00:00Z","fingerprint":"smoke"}]}'

code=$(curl -s -o /dev/null -w '%{http_code}' -X POST -d "$notification" http://127.0.0.1:18080/alertmanager)
[ "$code" = "401" ] || { echo "without the token: $code, expected 401"; exit 1; }

code=$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "Authorization: Bearer $token" -d "$notification" \
  http://127.0.0.1:18080/alertmanager)
[ "$code" = "204" ] || { echo "with the token: $code, expected 204"; exit 1; }

# Read whole, then searched: `curl | grep -q` can fail under pipefail (grep stops at the first match, the writer gets
# SIGPIPE): the same race as in demo-smoke-test.sh
recent=$(curl -fsS -H "Authorization: Bearer $token" http://127.0.0.1:18080/recent)
grep -q '"AIOpsServiceErrors"' <<< "$recent" || { echo "the notification is not in /recent"; exit 1; }

docker stop --time 25 "$name" > /dev/null
status=$(docker inspect --format '{{.State.ExitCode}}' "$name")
[ "$status" = "0" ] || { echo "exit code $status after SIGTERM, expected 0"; docker logs "$name"; exit 1; }
stop_logs=$(docker logs "$name" 2>&1)
grep -q '"msg":"stopping"' <<< "$stop_logs" || { echo "no clean stop in the logs"; exit 1; }
echo "smoke test passed: $image"
