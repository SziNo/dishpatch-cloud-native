# ==========================================================================================
# Who may do what for the app, phase by phase:
#   - External Secrets (Pod Identity): read the app's secrets, nothing else (C1, here).
#   - the services (Pod Identity): each only its own queues (C2, services.tf).
#   - GitHub Actions: upload the frontend and refresh CloudFront's cache (C3).
# No backend deploy role: with GitOps, Argo CD inside the cluster pulls the manifests from git.
# ==========================================================================================

locals {
  # The app's namespace: the ApplicationSet makes it from the folder k8s/apps/<project> (phase D).
  app_namespace = var.project_name

  # Where External Secrets runs: external-secrets.tf installs it with exactly these names.
  # The association below gives the role to this ServiceAccount in this namespace.
  external_secrets_namespace       = "external-secrets"
  external_secrets_service_account = "external-secrets"
}

# ---------- External Secrets: read the app's secrets (Pod Identity) ----------
data "aws_iam_policy_document" "external_secrets" {
  # Read the app's secrets (secrets.tf), by their ARNs. Nothing else: not another project's, not the platform's.
  statement {
    sid     = "ReadTheAppSecrets"
    actions = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"] # read only
    resources = concat(
      [
        aws_secretsmanager_secret.db_admin.arn,
        aws_secretsmanager_secret.config.arn,
        aws_secretsmanager_secret.cache.arn,
        aws_secretsmanager_secret.load.arn,
      ],
      [for secret in aws_secretsmanager_secret.db_role : secret.arn],
    )
  }
}

# The template's shared module: the Pod Identity trust, the role, the policy and the association.
module "external_secrets_role" {
  source = "../modules/pod-identity-role"

  name = "${var.project_name}-external-secrets" # the IAM role's name

  permissions = {
    policies = {
      read-secrets = data.aws_iam_policy_document.external_secrets.json # the policy above
    }
  }

  association = {
    cluster_name    = var.cluster_name
    namespace       = local.external_secrets_namespace
    service_account = local.external_secrets_service_account
  }
}

# ---------- GitHub Actions: who may assume the frontend deploy role (C3) ----------
# The GitHub OIDC provider: one per AWS account, and not ours (infra: create_github_oidc_provider = false). Looked up.
data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

# A GitHub token, for THIS repository, from a job in the production environment (only main, and my approval:
# github-setup.sh). Without the `sub` condition, any repository on GitHub could assume the role.
data "aws_iam_policy_document" "github_deploy_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [data.aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${var.github_oidc_subject_prefix}:environment:${var.github_environment}"]
    }
  }
}

# ---------- GitHub Actions: the frontend upload (the workflow comes in phase D) ----------
resource "aws_iam_role" "github_frontend" {
  name               = "${var.project_name}-gha-frontend"
  assume_role_policy = data.aws_iam_policy_document.github_deploy_trust.json
}

data "aws_iam_policy_document" "github_frontend" {
  # aws s3 sync lists the bucket to see what is already there (and what to delete with --delete).
  statement {
    sid       = "ListTheBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.frontend.arn]
  }

  # Upload and delete files: only in this bucket.
  statement {
    sid       = "WriteTheFiles"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.frontend.arn}/*"]
  }

  # After an upload: tell CloudFront to drop its cached index.html (and wait until it did).
  statement {
    sid       = "RefreshTheCache"
    actions   = ["cloudfront:CreateInvalidation", "cloudfront:GetInvalidation"]
    resources = [aws_cloudfront_distribution.frontend.arn]
  }
}

resource "aws_iam_role_policy" "github_frontend" {
  name   = "frontend-deploy"
  role   = aws_iam_role.github_frontend.id
  policy = data.aws_iam_policy_document.github_frontend.json
}
