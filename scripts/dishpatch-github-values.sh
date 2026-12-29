#!/usr/bin/env bash
# ==========================================================================================
# The frontend deploy's values (app-frontend-deploy.yml) into GitHub, from terraform/app's outputs. They change with
# every build (a new role ARN, bucket, distribution), so they are copied again every time. Environment-level: only
# the approved deploy job of `production` reads them.
#   secrets:   AWS_ROLE_FRONTEND_ARN, FRONTEND_BUCKET
#   variable:  CLOUDFRONT_DISTRIBUTION_ID
# The template's ./scripts/github-ci-secrets.sh sets the rest (CI_AWS_ENABLED and the infra values): a separate
# script, so the template's file stays as it is.
#
# Usage:  ./scripts/dishpatch-github-values.sh            # set them (dishpatch-prepare.sh runs it)
#         ./scripts/dishpatch-github-values.sh --delete   # delete them (after a teardown, if wanted)
# ==========================================================================================
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

ENVIRONMENT="production"
require_tools gh jq terraform
require_gh
REPO=$(gh_repo)

if [ "${1:-}" = "--delete" ]; then
  log "Deleting the frontend deploy's values from '$ENVIRONMENT'"
  for secret in AWS_ROLE_FRONTEND_ARN FRONTEND_BUCKET; do
    if gh secret delete "$secret" --env "$ENVIRONMENT" --repo "$REPO" 2> /dev/null; then
      info "deleted $secret"
    fi
  done
  if gh variable delete CLOUDFRONT_DISTRIBUTION_ID --env "$ENVIRONMENT" --repo "$REPO" 2> /dev/null; then
    info "deleted CLOUDFRONT_DISTRIBUTION_ID"
  fi
  exit 0
fi

outputs=$(tf app output -json 2> /dev/null) || fail "no terraform/app outputs: is it applied?"
output() { jq -r --arg name "$1" '.[$name].value // empty' <<< "$outputs"; }
[ -n "$(output github_frontend_role_arn)" ] || fail "no github_frontend_role_arn output: is terraform/app applied (phase C3)?"

log "The frontend deploy's values: secrets and a variable of '$ENVIRONMENT'"
gh secret set AWS_ROLE_FRONTEND_ARN --env "$ENVIRONMENT" --repo "$REPO" --body "$(output github_frontend_role_arn)"
gh secret set FRONTEND_BUCKET --env "$ENVIRONMENT" --repo "$REPO" --body "$(output frontend_bucket_name)"
gh variable set CLOUDFRONT_DISTRIBUTION_ID --env "$ENVIRONMENT" --repo "$REPO" --body "$(output cloudfront_distribution_id)"
