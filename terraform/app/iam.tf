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
      [aws_secretsmanager_secret.db_admin.arn, aws_secretsmanager_secret.config.arn, aws_secretsmanager_secret.cache.arn],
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
