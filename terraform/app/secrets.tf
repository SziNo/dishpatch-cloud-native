# ==========================================================================================
# The app's secrets in AWS Secrets Manager, under FIXED names: the ExternalSecrets in git (Argo CD) refer to them
# by name, so git holds no ARN and no account id. Terraform generates the passwords but NEVER keeps them: an
# ephemeral value goes through a write-only argument, so it is in no plan and no state.
#
# One secret per identity, so each process gets only its own (apps/dishpatch/db/README.md: "a running service gets
# only its own password, as DISHPATCH_DB_PASSWORD"):
#
#   dishpatch/db-admin      PGUSER, PGPASSWORD   the RDS master user: only the setup Job (psql -f setup.sql)
#   dishpatch/db-owner      password             migrate and seed-demo (DISHPATCH_DB_OWNER_PASSWORD); setup sets it
#   dishpatch/db-api        password             the api (DISHPATCH_DB_PASSWORD); the setup Job sets it
#   dishpatch/db-kitchen    password             the kitchen-worker
#   dishpatch/db-dispatch   password             the dispatch-worker
#   dishpatch/db-report     password             the sales-report CronJob
#   dishpatch/cache         password             the api (DISHPATCH_CACHE_PASSWORD): Valkey's auth token (C2)
#   dishpatch/load          password             the demo users' password (C3): the load generator signs in with it,
#                                                and the script that creates the users in Cognito sets it (phase D)
#   dishpatch/config        DISHPATCH_*          the settings Terraform knows: the database's and the cache's
#                                                addresses, the queues' URLs (C2), the sign-in (C3): not secret
#
# The setup Job's ExternalSecret takes the five role secrets and names them DISHPATCH_DB_<ROLE>_PASSWORD, as
# setup.sql reads them; each service's ExternalSecret takes only its own and names it DISHPATCH_DB_PASSWORD.
# ==========================================================================================

locals {
  # The five roles of setup.sql (apps/dishpatch/db/README.md). The names are fixed in the app's code
  # (Dishpatch.Data/DatabaseRoles.cs); here only the secrets are named after them.
  db_roles = toset(["owner", "api", "kitchen", "dispatch", "report"])

  # Where the pods find the RDS CA bundle (phase D mounts it there from a ConfigMap): the services and the Jobs
  # check the database's certificate against it (VerifyFull). The eu-west-1 bundle: the region's CAs only.
  rds_ca_path = "/etc/dishpatch/rds-ca/eu-west-1-bundle.pem"
}

# The six passwords: generated in the apply, forgotten right after it ("ephemeral").
# Letters and digits only: nothing to escape anywhere (a connection string, psql's \getenv, the RDS rules on / @ ").
ephemeral "random_password" "db_admin" {
  length  = 40    # about 238 bits: far beyond guessing
  special = false # letters and digits only
}

ephemeral "random_password" "db_role" {
  for_each = local.db_roles

  length  = 40
  special = false
}

# ---------- dishpatch/db-admin: the master user, for the setup Job only ----------
resource "aws_secretsmanager_secret" "db_admin" {
  name        = "${var.project_name}/db-admin"                             # the fixed name the ExternalSecret uses
  description = "The RDS master user: only the setup Job (roles, schemas)" # shown in the console

  # A lab: deleted at once on destroy. The default 30-day recovery window would keep the name taken,
  # and the next build would fail ("a secret with this name is already scheduled for deletion").
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "db_admin" {
  secret_id = aws_secretsmanager_secret.db_admin.id

  # psql's own variable names: the Job runs psql with them, nothing to map.
  secret_string_wo = jsonencode({
    PGUSER     = aws_db_instance.this.username             # dishpatch_admin
    PGPASSWORD = ephemeral.random_password.db_admin.result # the SAME value as password_wo in database.tf
  })
  secret_string_wo_version = var.db_password_version # written only when this number changes (or on create)

  lifecycle {
    # Terraform cannot see a write-only value drift. If the database is rebuilt, it gets the password of
    # THAT apply: this version is rebuilt with it in the same apply, so the two can never differ.
    replace_triggered_by = [aws_db_instance.this.id]
  }
}

# ---------- dishpatch/db-<role>: one secret per role ----------
# No replace_triggered_by here: the roles live inside the database, and the setup Job sets their passwords from
# these secrets on every run (setup.sql is safe to run again: that is how a password is changed). A rebuilt
# database gets its roles back with the same passwords at the next run of the Job.
resource "aws_secretsmanager_secret" "db_role" {
  for_each = local.db_roles

  name                    = "${var.project_name}/db-${each.key}"
  description             = "The database role dishpatch_${each.key}: its password"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "db_role" {
  for_each = local.db_roles

  secret_id = aws_secretsmanager_secret.db_role[each.key].id

  # One key, the same in every role's secret: each ExternalSecret names it as its process reads it.
  secret_string_wo = jsonencode({
    password = ephemeral.random_password.db_role[each.key].result
  })
  # A rotation: raise it, apply, run the setup Job, then restart the services (they read the password once, at the
  # start: apps/dishpatch's incident "rotated-password").
  secret_string_wo_version = var.db_password_version
}

# ---------- dishpatch/cache: Valkey's auth token, for the api (C2) ----------
resource "aws_secretsmanager_secret" "cache" {
  name                    = "${var.project_name}/cache"
  description             = "Valkey's auth token: the api only"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "cache" {
  secret_id = aws_secretsmanager_secret.cache.id

  # Write-only here too, even though the token itself is in the state (cache.tf says why): one copy fewer.
  secret_string_wo = jsonencode({
    password = random_password.cache.result
  })
  secret_string_wo_version = var.cache_password_version # the same number that makes a new token
}

# ---------- dishpatch/load: the demo users' password (C3) ----------
# The load generator's customers (customer-1 ... customer-5) sign in through the real sign-in page, like a person.
# Locally their password is "dishpatch"; here it is generated, and Cognito's policy asks for upper case, lower case
# and digits (identity.tf).
ephemeral "random_password" "load" {
  length      = 32
  special     = false
  min_upper   = 2
  min_lower   = 2
  min_numeric = 2
}

resource "aws_secretsmanager_secret" "load" {
  name                    = "${var.project_name}/load"
  description             = "The demo users' password: the load generator, and the script that creates the users"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "load" {
  secret_id = aws_secretsmanager_secret.load.id

  secret_string_wo = jsonencode({
    DISHPATCH_LOAD_PASSWORD = ephemeral.random_password.load.result # the load generator's own variable name
  })
  secret_string_wo_version = var.db_password_version # rotated with the others
}

# ---------- dishpatch/config: the settings from Terraform ----------
# Not secret, but made here and specific to this build (host names, queue URLs). External Secrets brings them into
# the pods like the secrets; each ExternalSecret takes only the keys its process needs (phase D).
resource "aws_secretsmanager_secret" "config" {
  name                    = "${var.project_name}/config"
  description             = "The services' settings from Terraform (addresses, queue URLs, TLS, sign-in)"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "config" {
  secret_id = aws_secretsmanager_secret.config.id

  # A normal (not write-only) value: nothing secret, so it may be in the state, and Terraform updates it
  # whenever one of the values changes.
  secret_string = jsonencode({
    DISHPATCH_DB_HOST          = aws_db_instance.this.address        # the database's private DNS name
    DISHPATCH_DB_PORT          = tostring(aws_db_instance.this.port) # 5432, as text: environment variables are text
    DISHPATCH_DB_NAME          = aws_db_instance.this.db_name        # dishpatch
    DISHPATCH_DB_TLS           = "VerifyFull"                        # TLS, the certificate AND the host name checked
    DISHPATCH_DB_TLS_CA_FILE   = local.rds_ca_path                   # the RDS CA bundle, mounted in phase D
    DISHPATCH_DB_MAX_POOL_SIZE = tostring(var.db_pool_size)          # connections per process

    # The cache (cache.tf): the primary endpoint, TLS checked against Amazon's public CAs (the image's own list).
    DISHPATCH_CACHE_HOST = aws_elasticache_replication_group.cache.primary_endpoint_address
    DISHPATCH_CACHE_PORT = tostring(aws_elasticache_replication_group.cache.port)
    DISHPATCH_CACHE_TLS  = "VerifyFull"

    # The queues (queues.tf). A URL holds the account id: that is why it is a setting, never in git.
    DISHPATCH_QUEUE_KITCHEN_URL      = aws_sqs_queue.this["kitchen"].url
    DISHPATCH_QUEUE_DISPATCH_URL     = aws_sqs_queue.this["dispatch"].url
    DISHPATCH_QUEUE_STATUS_URL       = aws_sqs_queue.this["status"].url
    DISHPATCH_QUEUE_KITCHEN_DLQ_URL  = aws_sqs_queue.dead_letter["kitchen"].url
    DISHPATCH_QUEUE_DISPATCH_DLQ_URL = aws_sqs_queue.dead_letter["dispatch"].url
    DISHPATCH_QUEUE_STATUS_DLQ_URL   = aws_sqs_queue.dead_letter["status"].url

    # Sign-in (identity.tf): the API checks every token against these, and tells the frontend (GET /api/config).
    DISHPATCH_AUTH_ISSUER         = local.cognito_issuer                # the exact `iss`
    DISHPATCH_AUTH_CLIENT_ID      = aws_cognito_user_pool_client.web.id # the frontend's app client
    DISHPATCH_AUTH_AUDIENCE       = aws_cognito_user_pool_client.web.id # a Cognito access token names it in client_id
    DISHPATCH_AUTH_AUDIENCE_CLAIM = "client_id"                         # Cognito's access tokens have no aud
    DISHPATCH_AUTH_GROUPS_CLAIM   = "cognito:groups"                    # staff, admin

    # The load generator: through CloudFront, like the browsers, and back to the address Cognito accepts.
    DISHPATCH_LOAD_URL          = local.frontend_url
    DISHPATCH_LOAD_REDIRECT_URL = "${local.frontend_url}/signed-in"

    # Whose X-Forwarded-For the services believe: the VPC (the Gateway's Envoy pods and, in C3, CloudFront's VPC
    # origin are in it). Narrower than the app's default (every private range).
    DISHPATCH_TRUSTED_PROXIES = data.aws_vpc.this.cidr_block
  })
}
