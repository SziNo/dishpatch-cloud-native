# No defaults on purpose: every value comes from terraform.tfvars (like the other roots).

variable "project_name" {
  description = "Short project name (the same as in terraform/infra/)."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,18}[a-z0-9]$", var.project_name)) # the same rule as in infra
    error_message = "project_name must be 3-20 chars: lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "owner" {
  description = "A short handle (not an e-mail): the Owner tag on every resource."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,31}$", var.owner)) # no @: an e-mail address cannot slip in
    error_message = "owner must be 2-32 chars: lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "region" {
  description = "AWS region (the same as in terraform/infra/)."
  type        = string

  validation {
    condition     = can(regex("^[a-z]{2}(-[a-z]+)+-[0-9]$", var.region)) # e.g. eu-west-1
    error_message = "region must look like an AWS region, e.g. eu-west-1."
  }
}

variable "cluster_name" {
  description = "Name of the EKS cluster created by terraform/infra/ (infra: terraform output -raw cluster_name)."
  type        = string
}

# ---------- The database (RDS PostgreSQL), C1 ----------
variable "db_instance_class" {
  description = "RDS instance class, e.g. db.t4g.small (2 vCPU burstable, 2 GiB: room for the connections of every service and a noisy report)."
  type        = string
}

variable "db_engine_version" {
  description = "PostgreSQL MAJOR version, e.g. \"18\": RDS picks the newest minor and keeps it up to date."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+$", var.db_engine_version)) # 18, not 18.7: the minor is updated automatically
    error_message = "db_engine_version must be a major version only, e.g. \"18\" (the minor is updated automatically)."
  }
}

variable "db_allocated_storage_gb" {
  description = "The database's disk in GB (gp3). 20 is the minimum of RDS gp3."
  type        = number

  validation {
    condition     = var.db_allocated_storage_gb >= 20 && var.db_allocated_storage_gb <= 100 # a lab: more only costs money
    error_message = "db_allocated_storage_gb must be 20-100 (a lab: more only costs money)."
  }
}

variable "db_pool_size" {
  description = "Database connections per process (DISHPATCH_DB_MAX_POOL_SIZE). Two copies of api, kitchen-worker and dispatch-worker: 6 x this, plus migrate, the sales report's readers and an administrator, must stay under max_connections."
  type        = number

  validation {
    condition     = var.db_pool_size >= 1 && var.db_pool_size <= 20 # the app's default is 20
    error_message = "db_pool_size must be 1-20."
  }
}

# ---------- The secrets (secrets.tf) ----------
variable "db_password_version" {
  description = "Version of the six database passwords (the master user and the five roles): raise it by one to generate new ones."
  type        = number

  validation {
    condition     = var.db_password_version >= 1 && floor(var.db_password_version) == var.db_password_version # a whole number
    error_message = "db_password_version must be a whole number, 1 or more."
  }
}

# ---------- The cache (ElastiCache for Valkey), C2 ----------
variable "cache_node_type" {
  description = "ElastiCache node type, e.g. cache.t4g.micro (0.5 GiB: the menus and the live updates are small)."
  type        = string
}

variable "cache_engine_version" {
  description = "Valkey version ElastiCache runs, e.g. \"8.1\" (aws elasticache describe-cache-engine-versions --engine valkey)."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+\\.[0-9]+$", var.cache_engine_version)) # major.minor, as ElastiCache names them
    error_message = "cache_engine_version must be major.minor, e.g. \"8.1\"."
  }
}

variable "cache_password_version" {
  description = "Version of Valkey's auth token: raise it by one to generate a new one."
  type        = number

  validation {
    condition     = var.cache_password_version >= 1 && floor(var.cache_password_version) == var.cache_password_version
    error_message = "cache_password_version must be a whole number, 1 or more."
  }
}

# ---------- GitHub Actions (the frontend deploy role, iam.tf), C3 ----------
variable "github_oidc_subject_prefix" {
  description = "The start of the `sub` claim of this repository's GitHub tokens: the same as in terraform/infra/."
  type        = string
}

variable "github_environment" {
  description = "The GitHub environment of the deploy jobs: the same as in terraform/infra/ (production)."
  type        = string
}

# ---------- External Secrets ----------
variable "external_secrets_chart_version" {
  description = "Version of the external-secrets Helm chart (charts.external-secrets.io), e.g. 3.0.0."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+$", var.external_secrets_chart_version)) # an exact version
    error_message = "external_secrets_chart_version must be an exact version like 3.0.0 (no range, no v)."
  }
}
