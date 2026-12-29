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

# ---------- The queues and the cache (C2) ----------
output "queue_names" {
  description = "The queues and their dead-letter queues: aws sqs get-queue-attributes shows their depth."
  value = {
    for name in local.queues : name => {
      queue       = aws_sqs_queue.this[name].name
      dead_letter = aws_sqs_queue.dead_letter[name].name
    }
  }
}

output "cache_host" {
  description = "Valkey's primary endpoint (it is also in dishpatch/config). Private: resolves only inside the VPC."
  value       = aws_elasticache_replication_group.cache.primary_endpoint_address
}

# ---------- The frontend and sign-in (C3): what the deploy workflow and the user script need ----------
output "frontend_url" {
  description = "The app's address: CloudFront's own domain."
  value       = local.frontend_url
}

output "frontend_bucket_name" {
  description = "The bucket the deploy uploads the built frontend to."
  value       = aws_s3_bucket.frontend.bucket
}

output "cloudfront_distribution_id" {
  description = "The distribution: the deploy invalidates index.html here after an upload."
  value       = aws_cloudfront_distribution.frontend.id
}

output "cognito_user_pool_id" {
  description = "The user pool: the demo users are created here (phase D), aws cognito-idp admin-create-user --user-pool-id <this>."
  value       = aws_cognito_user_pool.this.id
}

output "cognito_issuer" {
  description = "The tokens' issuer (DISHPATCH_AUTH_ISSUER)."
  value       = local.cognito_issuer
}

output "cognito_sign_in_domain" {
  description = "The hosted sign-in pages and the token endpoint."
  value       = local.cognito_domain_url
}

output "content_security_policy" {
  description = "The CSP CloudFront sends, made from apps/dishpatch/frontend/vite.config.ts: compare with the browser."
  value       = local.content_security_policy
}

output "github_frontend_role_arn" {
  description = "GitHub Actions assumes this role to upload the frontend (phase D)."
  value       = aws_iam_role.github_frontend.arn
}

# ---------- The secrets: their names (the ExternalSecrets in phase D use them) ----------
output "secret_names" {
  description = "The secrets: aws secretsmanager get-secret-value --secret-id <name> shows a value (only for checking)."
  value = merge(
    {
      db_admin = aws_secretsmanager_secret.db_admin.name
      cache    = aws_secretsmanager_secret.cache.name
      load     = aws_secretsmanager_secret.load.name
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

output "service_role_arns" {
  description = "The services' Pod Identity roles (each only its own queues)."
  value       = { for name, role in module.service_role : name => role.role_arn }
}
