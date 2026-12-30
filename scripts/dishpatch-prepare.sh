#!/usr/bin/env bash
# ==========================================================================================
# What a fresh build of Dishpatch needs after ./scripts/apply-all.sh and the app's first sync, in one command
# (phase D3). Run it once per build, when Argo CD shows the app Synced and Healthy. Safe to run again.
#
#   1. the demo users in Cognito    the Keycloak realm's users (apps/dishpatch/keycloak/dishpatch-realm.json): the
#                                   same user names and groups, the password of dishpatch/load (never printed)
#   2. their rows in the database   seed-demo made them with Keycloak's `sub`; the Job k8s/jobs/link-demo-users
#                                   gives them Cognito's (it cannot be chosen), so the staff keep their restaurants
#   3. the faults ConfigMap         only if missing: terraform/app makes it (faults.tf), outside git
#   4. the frontend deploy's values in GitHub (scripts/dishpatch-github-values.sh), then its first run
#
# Usage:  ./scripts/dishpatch-prepare.sh
# ==========================================================================================
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

NS="dishpatch"
REALM="$REPO_ROOT/apps/dishpatch/keycloak/dishpatch-realm.json"

require_tools terraform aws kubectl jq gh
require_aws
require_gh
kubectl get namespace "$NS" > /dev/null 2>&1 || fail "no namespace $NS: is the app deployed? (kubectl -n argocd get applications)"
kubectl -n "$NS" get secret owner > /dev/null 2>&1 || fail "no Secret owner yet (External Secrets): wait for the app's first sync"
kubectl -n "$NS" get configmap rds-ca > /dev/null 2>&1 || fail "no ConfigMap rds-ca yet: wait for the app's first sync"

region=$(tfvar "$TF_DIR/bootstrap/terraform.tfvars" region)
project=$(tfvar "$TF_DIR/bootstrap/terraform.tfvars" project_name)
pool_id=$(tf app output -raw cognito_user_pool_id 2> /dev/null) || fail "no cognito_user_pool_id output: is terraform/app applied?"

# ---------- 1. The demo users in Cognito ----------
log "1. The demo users in Cognito (user pool $pool_id)"
# The password: read here, given to Cognito, never printed or written to a file.
password=$(aws secretsmanager get-secret-value --region "$region" --secret-id "$project/load" \
  --query SecretString --output text | jq -r .DISHPATCH_LOAD_PASSWORD)
if [ -z "$password" ] || [ "$password" = "null" ]; then
  fail "no DISHPATCH_LOAD_PASSWORD in the secret $project/load"
fi

sql=""
while IFS=$'\t' read -r user keycloak_sub group; do
  if ! aws cognito-idp admin-get-user --region "$region" --user-pool-id "$pool_id" --username "$user" > /dev/null 2>&1; then
    # No e-mail, no message: the account exists at once, with the password below.
    aws cognito-idp admin-create-user --region "$region" --user-pool-id "$pool_id" --username "$user" \
      --message-action SUPPRESS > /dev/null
  fi
  aws cognito-idp admin-set-user-password --region "$region" --user-pool-id "$pool_id" --username "$user" \
    --password "$password" --permanent
  if [ -n "$group" ]; then
    aws cognito-idp admin-add-user-to-group --region "$region" --user-pool-id "$pool_id" --username "$user" \
      --group-name "$group"
  fi
  cognito_sub=$(aws cognito-idp admin-get-user --region "$region" --user-pool-id "$pool_id" --username "$user" \
    --query "UserAttributes[?Name=='sub'].Value | [0]" --output text)
  info "$user ${group:+($group) }-> $cognito_sub"
  # Only letters, digits and dashes in both: the realm file's ids and Cognito's UUIDs.
  [[ "$keycloak_sub$cognito_sub" =~ ^[0-9a-f-]+$ ]] || fail "unexpected sub for $user"
  sql+="UPDATE dishpatch.users SET subject = '$cognito_sub' WHERE subject = '$keycloak_sub';"$'\n'
done < <(jq -r '.users[] | [.username, .id, ((.groups // [])[0] // "" | ltrimstr("/"))] | @tsv' "$REALM")

# ---------- 2. Their rows in the database ----------
log "2. The demo users' rows get their Cognito sub (Job link-demo-users)"
kubectl -n "$NS" create configmap demo-subjects --from-literal=link.sql="$sql" --dry-run=client -o yaml \
  | kubectl apply -f - > /dev/null
kubectl -n "$NS" delete job link-demo-users --ignore-not-found > /dev/null
kubectl apply -k "$REPO_ROOT/k8s/jobs/link-demo-users" > /dev/null
if ! kubectl -n "$NS" wait --for=condition=complete job/link-demo-users --timeout=5m > /dev/null; then
  kubectl -n "$NS" logs job/link-demo-users --tail=30 >&2 || true
  fail "the Job link-demo-users did not complete (its log is above)"
fi
linked=$(kubectl -n "$NS" logs job/link-demo-users | grep -c "^UPDATE 1" || true)
info "$linked rows linked (0 on a second run: they were linked before)"

# ---------- 3. The faults ConfigMap ----------
log "3. The faults ConfigMap (empty, outside git)"
# terraform/app makes it (faults.tf), before the first pod; this is only the fallback for a build made before that.
if kubectl -n "$NS" get configmap faults > /dev/null 2>&1; then
  info "it exists (terraform/app made it): left as it is (a scenario may be running)"
else
  kubectl -n "$NS" create configmap faults --from-file=faults.json="$REPO_ROOT/apps/dishpatch/faults/faults.json" > /dev/null
  info "created from apps/dishpatch/faults/faults.json ({})"
fi

# ---------- 4. The frontend ----------
log "4. The frontend deploy's values in GitHub, then its first run"
"$REPO_ROOT/scripts/dishpatch-github-values.sh"
gh workflow run app-frontend-deploy.yml --ref main
info "started: approve it in GitHub (the production environment), then: gh run watch"

log "Done: $(tf app output -raw frontend_url) (sign in as customer-1, staff-bistro or admin)"
info "The password is in Secrets Manager ($project/load); it is not printed here."
