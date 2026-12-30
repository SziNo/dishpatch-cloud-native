# ==========================================================================================
# The analyzer in the cluster (phases P4b, P5a). It receives Alertmanager's notifications (its webhook), collects
# the window around them from Prometheus, Loki, Tempo and the Kubernetes API, and diagnoses it (the rules, then the
# model within its hourly budget). What it needs:
#   - a webhook token: Alertmanager sends it, the analyzer checks it. The cluster does not enforce NetworkPolicies
#     (the VPC CNI's policy agent is off in the template), so the token, not the network, keeps other pods out.
#   - read-only Kubernetes rights for the collectors: pods, events, workloads, Argo CD Applications; NO Secrets.
#   - a Bedrock role through Pod Identity: one model, only through its EU inference profile.
#   - the Deployment: one replica, the restricted pod security profile, on an app node; the recordings (P5b) on an
#     emptyDir: they live as long as the pod, scripts/aiops-snapshot.sh downloads them.
# ==========================================================================================

locals {
  analyzer_name   = "analyzer" # the Deployment, the Service (the root's Alertmanager URL uses it), the ServiceAccount
  analyzer_labels = { "app.kubernetes.io/name" = local.analyzer_name, "app.kubernetes.io/part-of" = "aiops" }

  # The Bedrock policy, the cost guardian's shape (terraform/account/ai_summary.tf): the profile, and the model
  # behind it only through the profile. "eu.amazon.nova-lite-v1:0" -> "amazon.nova-lite-v1:0"
  bedrock_base_model  = replace(var.settings.bedrock_model_id, "/^(eu|us|apac|global)\\./", "")
  bedrock_is_profile  = local.bedrock_base_model != var.settings.bedrock_model_id
  bedrock_profile_arn = "arn:aws:bedrock:${var.region}:${data.aws_caller_identity.current.account_id}:inference-profile/${var.settings.bedrock_model_id}"
}

data "aws_caller_identity" "current" {}

# ---------- The webhook token ----------
resource "random_password" "webhook" {
  count = local.analyzer ? 1 : 0

  length  = 40
  special = false # letters and digits: no quoting trouble in a header
}

# The analyzer's copy: read into ANALYZER_WEBHOOK_TOKEN
resource "kubernetes_secret_v1" "analyzer_token" {
  count = local.analyzer ? 1 : 0

  metadata {
    name      = "${local.analyzer_name}-webhook"
    namespace = kubernetes_namespace_v1.this.metadata[0].name
  }
  data = { token = random_password.webhook[0].result }
}

# Alertmanager's copy, in ITS namespace: mounted at /etc/alertmanager/secrets/<name>/token (the root's aiops.tf adds
# it to alertmanagerSpec.secrets). Until this exists, a new Alertmanager pod waits for it (a few minutes on the
# first apply, then never again).
resource "kubernetes_secret_v1" "alertmanager_token" {
  count = local.analyzer ? 1 : 0

  metadata {
    name      = var.webhook_secret_name
    namespace = var.monitoring_namespace
  }
  data = { token = random_password.webhook[0].result }
}

# ---------- Read-only Kubernetes rights (for the collectors, phase P5) ----------
resource "kubernetes_service_account_v1" "analyzer" {
  count = local.analyzer ? 1 : 0

  metadata {
    name      = local.analyzer_name
    namespace = kubernetes_namespace_v1.this.metadata[0].name
    labels    = local.analyzer_labels
  }
}

resource "kubernetes_cluster_role_v1" "analyzer" {
  count = local.analyzer ? 1 : 0

  metadata {
    name   = "aiops-analyzer-read"
    labels = local.analyzer_labels
  }

  # What runs where, and what happened to it. No "secrets", no "configmaps" (apps keep settings there that can be
  # sensitive), no write verb anywhere.
  rule {
    api_groups = [""]
    resources  = ["pods", "services", "endpoints", "nodes", "namespaces", "events"]
    verbs      = ["get", "list", "watch"]
  }
  rule {
    api_groups = ["events.k8s.io"]
    resources  = ["events"]
    verbs      = ["get", "list", "watch"]
  }
  # The rollouts: which version ran when (a ReplicaSet per version of a Deployment)
  rule {
    api_groups = ["apps"]
    resources  = ["deployments", "replicasets", "statefulsets", "daemonsets"]
    verbs      = ["get", "list", "watch"]
  }
  # What Argo CD synced, and from which commit (its Applications' history)
  rule {
    api_groups = ["argoproj.io"]
    resources  = ["applications"]
    verbs      = ["get", "list", "watch"]
  }
}

resource "kubernetes_cluster_role_binding_v1" "analyzer" {
  count = local.analyzer ? 1 : 0

  metadata {
    name   = "aiops-analyzer-read"
    labels = local.analyzer_labels
  }
  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = kubernetes_cluster_role_v1.analyzer[0].metadata[0].name
  }
  subject {
    kind      = "ServiceAccount"
    name      = kubernetes_service_account_v1.analyzer[0].metadata[0].name
    namespace = kubernetes_namespace_v1.this.metadata[0].name
  }
}

# ---------- Bedrock through Pod Identity ----------
data "aws_iam_policy_document" "bedrock" {
  # A profile ID: step 1, the profile itself (in our region and account)
  dynamic "statement" {
    for_each = local.bedrock_is_profile ? [1] : []
    content {
      sid       = "InvokeThroughTheProfile"
      actions   = ["bedrock:InvokeModel"] # the Converse API is authorized as InvokeModel
      resources = [local.bedrock_profile_arn]
    }
  }

  # A profile ID: step 2, the model behind it, in whichever EU region the profile picks, only through the profile
  dynamic "statement" {
    for_each = local.bedrock_is_profile ? [1] : []
    content {
      sid       = "TheModelBehindTheProfile"
      actions   = ["bedrock:InvokeModel"]
      resources = ["arn:aws:bedrock:*::foundation-model/${local.bedrock_base_model}"]

      condition {
        test     = "StringEquals"
        variable = "bedrock:InferenceProfileArn"
        values   = [local.bedrock_profile_arn]
      }
    }
  }

  # A plain model ID (no profile): the model in our region only
  dynamic "statement" {
    for_each = local.bedrock_is_profile ? [] : [1]
    content {
      sid       = "InvokeOneModel"
      actions   = ["bedrock:InvokeModel"]
      resources = ["arn:aws:bedrock:${var.region}::foundation-model/${var.settings.bedrock_model_id}"]
    }
  }
}

module "analyzer_role" {
  source = "../../../modules/pod-identity-role" # terraform/modules/, shared by several roots
  count  = local.analyzer ? 1 : 0

  name        = "${var.cluster_name}-aiops-analyzer"
  permissions = { policies = { bedrock = data.aws_iam_policy_document.bedrock.json } }

  association = {
    cluster_name    = var.cluster_name
    namespace       = kubernetes_namespace_v1.this.metadata[0].name
    service_account = kubernetes_service_account_v1.analyzer[0].metadata[0].name
  }
}

# ---------- The Deployment and its Service ----------
resource "kubernetes_deployment_v1" "analyzer" {
  count = local.analyzer ? 1 : 0

  metadata {
    name      = local.analyzer_name
    namespace = kubernetes_namespace_v1.this.metadata[0].name
    labels    = local.analyzer_labels
  }

  spec {
    replicas = 1 # one is enough: Alertmanager retries a failed notification, and it keeps state only in memory
    selector {
      match_labels = { "app.kubernetes.io/name" = local.analyzer_name }
    }

    template {
      metadata {
        labels = local.analyzer_labels
        annotations = {
          # A new token (a re-created password) restarts the pod, so it reads the new one
          "aiops.platform/token-version" = sha1(random_password.webhook[0].result)
        }
      }

      spec {
        service_account_name = kubernetes_service_account_v1.analyzer[0].metadata[0].name
        node_selector        = { "node-role" = "apps" }

        # The restricted pod security profile, met by the pod itself (the namespace cannot enforce it: Beyla in
        # the same namespace is privileged)
        security_context {
          run_as_non_root = true
          run_as_user     = 65532 # distroless' nonroot
          run_as_group    = 65532
          seccomp_profile {
            type = "RuntimeDefault"
          }
        }

        # The recordings live as long as the pod: download what you want to keep (scripts/aiops-snapshot.sh).
        # 30 snapshots of a small app are a few MiB; the limit only stops a runaway.
        volume {
          name = "recordings"
          empty_dir {
            size_limit = "1Gi"
          }
        }

        container {
          name  = local.analyzer_name
          image = var.settings.analyzer_image
          # The live analysis (phase P5a): the sources it reads, and the model's budget (0: the rules alone)
          args = [
            "serve", "-listen", ":8080",
            "-prometheus", local.prometheus,
            "-loki", local.loki,
            "-tempo", local.tempo_query,
            "-method", var.settings.model_calls_per_hour > 0 ? "model" : "rules",
            "-model-id", var.settings.bedrock_model_id,
            "-max-calls-per-hour", tostring(var.settings.model_calls_per_hour),
            # Evidence from this long before the first alert: short enough that a finished incident stays out
            "-lookback", var.settings.analyzer_lookback,
            # P5b: every analysis' snapshot and diagnosis saved (scripts/aiops-snapshot.sh downloads them)
            "-record", "/var/lib/analyzer/snapshots",
            "-keep-snapshots", "30",
          ]

          port {
            name           = "http"
            container_port = 8080
          }

          env {
            name = "ANALYZER_WEBHOOK_TOKEN"
            value_from {
              secret_key_ref {
                name = kubernetes_secret_v1.analyzer_token[0].metadata[0].name
                key  = "token"
              }
            }
          }
          # For the model step: the SDK reads the region from here; the credentials come from Pod Identity
          env {
            name  = "AWS_REGION"
            value = var.region
          }

          security_context {
            allow_privilege_escalation = false
            read_only_root_filesystem  = true
            capabilities {
              drop = ["ALL"]
            }
          }

          resources {
            requests = { cpu = "10m", memory = "32Mi" }
            limits   = { memory = "128Mi" }
          }

          # The recordings: the root filesystem is read-only, this is the one writable place
          volume_mount {
            name       = "recordings"
            mount_path = "/var/lib/analyzer"
          }

          liveness_probe {
            http_get {
              path = "/healthz"
              port = "http"
            }
            period_seconds = 20
          }
          readiness_probe {
            http_get {
              path = "/healthz"
              port = "http"
            }
            period_seconds = 10
          }
        }
      }
    }
  }

  # The Bedrock role must be associated before the pod starts: Pod Identity hands out credentials at pod start
  depends_on = [module.analyzer_role]
}

resource "kubernetes_service_v1" "analyzer" {
  count = local.analyzer ? 1 : 0

  metadata {
    name      = local.analyzer_name
    namespace = kubernetes_namespace_v1.this.metadata[0].name
    labels    = local.analyzer_labels
  }
  spec {
    selector = { "app.kubernetes.io/name" = local.analyzer_name }
    port {
      name        = "http"
      port        = 8080
      target_port = "http"
    }
  }
}
