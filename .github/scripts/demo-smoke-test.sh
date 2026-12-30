#!/usr/bin/env bash
# Smoke test of the example workload's images: the healthy one answers 200 through a two-service chain, the faulty one
# fails a good share of its requests, and both stop cleanly on SIGTERM.
# Usage: .github/scripts/demo-smoke-test.sh <healthy image> <faulty image>
set -euo pipefail

healthy="${1:?usage: $0 <healthy image> <faulty image>}"
faulty="${2:?usage: $0 <healthy image> <faulty image>}"
net="demo-smoke-$$"

cleanup() { docker rm -f "$net-pricing" "$net-cart" "$net-faulty" > /dev/null 2>&1 || true; docker network rm "$net" > /dev/null 2>&1 || true; }
trap cleanup EXIT
docker network create "$net" > /dev/null

run() { docker run -d --network "$net" --read-only --cap-drop ALL --security-opt no-new-privileges "$@" > /dev/null; }
run --name "$net-pricing" -e NAME=pricing "$healthy"
run --name "$net-cart" -e NAME=cart -e "CALLS=http://$net-pricing:8080/" -p 127.0.0.1:18090:8080 "$healthy"
run --name "$net-faulty" -e NAME=pricing -p 127.0.0.1:18091:8080 "$faulty"

wait_up() {
  for _ in $(seq 1 20); do curl -fsS "http://127.0.0.1:$1/healthz" > /dev/null 2>&1 && return 0; sleep 0.5; done
  echo "port $1 did not come up"; return 1
}
wait_up 18090
wait_up 18091

code=$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:18090/)
[ "$code" = "200" ] || { echo "healthy chain: $code, expected 200"; docker logs "$net-cart"; exit 1; }

failed=0
for _ in $(seq 1 50); do
  [ "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:18091/)" = "500" ] && failed=$((failed + 1))
done
# 30 % of 50 is 15; anything between 3 and 35 shows the fault is there without making the test flaky
[ "$failed" -ge 3 ] && [ "$failed" -le 35 ] || { echo "faulty image: $failed of 50 failed, expected about 15"; exit 1; }
# The logs into a variable first: `docker logs | grep -q` fails now and then under pipefail. grep -q stops at the first
# match, docker logs gets SIGPIPE while it still writes, the pipe's status is 141, and the error was there all along
# (Dishpatch's pull request #24, 2026-12-30).
faulty_logs=$(docker logs "$net-faulty" 2>&1)
grep -q '"level":"ERROR"' <<< "$faulty_logs" || { echo "the faulty image logs no error"; exit 1; }

for name in "$net-cart" "$net-faulty"; do
  docker stop --time 15 "$name" > /dev/null
  status=$(docker inspect --format '{{.State.ExitCode}}' "$name")
  [ "$status" = "0" ] || { echo "$name: exit code $status after SIGTERM"; exit 1; }
done
echo "smoke test passed: $healthy, $faulty ($failed of 50 failed)"
