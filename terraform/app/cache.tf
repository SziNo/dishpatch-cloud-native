# ==========================================================================================
# The cache (C2): ElastiCache for Valkey, one node. It keeps the menus, and carries the live updates between the api's
# pods (the SignalR backplane): a status change seen by one pod reaches the browsers connected to the other.
# In the private subnets, reachable from the cluster's nodes only, TLS and an auth token required.
# ==========================================================================================

resource "aws_elasticache_subnet_group" "cache" {
  name       = "${var.project_name}-cache"
  subnet_ids = local.private_subnet_ids # cluster.tf: the private subnets of the cluster
}

# The cache's firewall: no egress block, so no "allow all out" rule (it only answers), as the database's.
resource "aws_security_group" "cache" {
  name        = "${var.project_name}-cache"
  description = "Valkey, reachable only from the EKS nodes"
  vpc_id      = local.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "cache_from_nodes" {
  security_group_id            = aws_security_group.cache.id
  description                  = "Valkey from the EKS nodes (pods)"
  referenced_security_group_id = local.cluster_security_group_id # every node of the cluster
  ip_protocol                  = "tcp"
  from_port                    = 6379
  to_port                      = 6379
}

# The auth token. Not ephemeral, unlike the database's passwords: the replication group has no write-only argument
# for it, so it is in the state (encrypted in S3, readable only with the state's rights). Written out as a decision.
# Letters and digits: ElastiCache refuses @, " and / in a token.
resource "random_password" "cache" {
  length  = 40
  special = false

  keepers = {
    version = var.cache_password_version # raise it to get a new token (ElastiCache rotates it without a restart)
  }
}

resource "aws_elasticache_replication_group" "cache" {
  replication_group_id = "${var.project_name}-cache"
  description          = "Dishpatch: the menu cache and the live updates between the api pods"

  engine         = "valkey"
  engine_version = var.cache_engine_version # e.g. 8.1: what ElastiCache offers (the local stack runs Valkey 9)
  node_type      = var.cache_node_type      # e.g. cache.t4g.micro
  port           = 6379

  # One node, no replica: a lab. Production: 2 or more, with automatic failover in another zone.
  num_cache_clusters         = 1
  automatic_failover_enabled = false
  multi_az_enabled           = false

  subnet_group_name  = aws_elasticache_subnet_group.cache.name
  security_group_ids = [aws_security_group.cache.id]

  at_rest_encryption_enabled = true       # with the AWS-managed key: free
  transit_encryption_enabled = true       # TLS: the app connects with DISHPATCH_CACHE_TLS=VerifyFull
  transit_encryption_mode    = "required" # no plain-text connection at all
  auth_token                 = random_password.cache.result
  auth_token_update_strategy = "ROTATE" # a new token: the old one keeps working until the services are restarted

  snapshot_retention_limit = 0    # no backups: the cache can be rebuilt from the database at any time
  apply_immediately        = true # changes now, not in the next maintenance window
}
