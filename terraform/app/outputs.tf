# What the root made: the first check after an apply (terraform -chdir=terraform/app output).
# No secret here: the secrets' NAMES only, the values stay in Secrets Manager.

# ---------- The database ----------
output "db_host" {
  description = "The database's DNS name (it is also in the secret dishpatch/config). Private: resolves only inside the VPC."
  value       = aws_db_instance.this.address
}

output "db_engine_version" {
  description = "The PostgreSQL version RDS runs (major.minor): compare with the pin in apps/dishpatch/compose.yaml."
  value       = aws_db_instance.this.engine_version_actual
}

# ---------- The secrets: their names (the ExternalSecrets in phase D use them) ----------
output "secret_names" {
  description = "The secrets: aws secretsmanager get-secret-value --secret-id <name> shows a value (only for checking)."
  value = merge(
    {
      db_admin = aws_secretsmanager_secret.db_admin.name
      config   = aws_secretsmanager_secret.config.name
    },
    { for role, secret in aws_secretsmanager_secret.db_role : "db_${role}" => secret.name },
  )
}

# ---------- The roles ----------
output "external_secrets_role_arn" {
  description = "External Secrets' Pod Identity role (reads the app's secrets)."
  value       = module.external_secrets_role.role_arn
}
