# ==========================================================================================
# The AIOps layer (phase P4): this template's own addition to the platform, in its own file of this root, so a merge
# of the upstream template (eks-platform-template) touches it nowhere. Its module: modules/aiops.
# Two lines elsewhere in this root use it: main.tf passes local.aiops_observability_values to the observability
# module, and local.aiops_denied_namespaces to the GitOps module.
# ==========================================================================================

variable "enable_aiops" {
  description = "true = the AIOps layer in the aiops namespace: Tempo (traces, and metrics made from them), Beyla (traces with no change in the app), general alerts per service, and the analyzer (with aiops.analyzer_image set). Needs enable_observability = true."
  type        = bool

  validation {
    condition     = !var.enable_aiops || var.enable_observability
    error_message = "enable_aiops needs enable_observability = true: Tempo writes its metrics into that Prometheus, the alerts run there, Grafana shows the traces."
  }
}

variable "aiops" {
  description = "Chart versions, trace retention, Tempo's volume, the general alerts' thresholds, the analyzer's image and model (used only if enable_aiops = true)."
  type = object({
    tempo_chart_version   = string
    beyla_chart_version   = string
    trace_retention_hours = number
    tempo_volume_gi       = number
    # Tempo's memory limit; 1Gi ran out after about 80 minutes of steady load (live session 2026-12-30)
    tempo_memory_limit   = optional(string, "2Gi")
    analyzer_image       = string # ghcr.io/<owner>/<repo>/analyzer:<git sha> (analyzer-image.yml); "" = no analyzer
    bedrock_model_id     = string # the model the analyzer may call, e.g. the EU inference profile of Amazon Nova Lite
    model_calls_per_hour = number # the live analysis' model budget; 0 = the rules alone, no Bedrock call at all
    # How far back before the first alert the analyzer collects evidence. Shorter = an earlier, finished incident
    # stays out of the next one's evidence (live session 2026-12-30: 30m mixed two incidents together).
    analyzer_lookback = optional(string, "10m")
    alerts = object({
      error_ratio             = number # the share of failing requests that alerts (0.05 = 5 %)
      latency_p95_seconds     = number # the p95 latency floor: slower than this ...
      latency_jump            = number # ... AND this many times the service's own last hour
      min_requests_per_second = number # quieter services never alert (one failure out of three requests is no incident)
      for_duration            = string # how long it must last, e.g. "5m"
    })
  })

  validation {
    condition     = var.aiops.trace_retention_hours >= 1 && var.aiops.tempo_volume_gi >= 5
    error_message = "aiops: trace_retention_hours must be at least 1, tempo_volume_gi at least 5."
  }

  validation {
    condition     = var.aiops.alerts.error_ratio > 0 && var.aiops.alerts.error_ratio < 1 && var.aiops.alerts.latency_jump > 1
    error_message = "aiops.alerts: error_ratio must be between 0 and 1 (0.05 = 5 %), latency_jump above 1."
  }

  validation {
    # A tag or a digest, never :latest: the Deployment must change when the image does, and show which one runs
    condition = var.aiops.analyzer_image == "" || (
      can(regex("^[a-z0-9][a-z0-9./_-]*(:[A-Za-z0-9._-]+|@sha256:[a-f0-9]{64})$", var.aiops.analyzer_image)) &&
      !endswith(var.aiops.analyzer_image, ":latest")
    )
    error_message = "aiops.analyzer_image must be \"\" or an image with a tag or digest (not :latest), e.g. ghcr.io/<owner>/<repo>/analyzer:<git sha>."
  }

  validation {
    condition     = var.aiops.model_calls_per_hour >= 0 && var.aiops.model_calls_per_hour <= 600
    error_message = "aiops.model_calls_per_hour must be between 0 (the rules alone) and 600."
  }

  validation {
    condition     = can(regex("^[a-z0-9.:-]+$", var.aiops.bedrock_model_id))
    error_message = "aiops.bedrock_model_id must look like a Bedrock model or inference profile ID, e.g. eu.amazon.nova-lite-v1:0."
  }

  validation {
    condition     = can(regex("^[0-9]+[smh]$", var.aiops.analyzer_lookback))
    error_message = "aiops.analyzer_lookback must be a duration like 10m or 1h."
  }

  validation {
    condition     = can(regex("^[0-9]+(Mi|Gi)$", var.aiops.tempo_memory_limit))
    error_message = "aiops.tempo_memory_limit must be a size like 2Gi or 1536Mi."
  }

  validation {
    condition     = can(regex("^[0-9]+[smh]$", var.aiops.alerts.for_duration))
    error_message = "aiops.alerts.for_duration must be a duration like 5m, 30s or 1h."
  }
}

locals {
  aiops_analyzer = var.enable_aiops && var.aiops.analyzer_image != ""

  # The Secret (in monitoring) with the analyzer's webhook token: the module creates it, Alertmanager mounts it.
  # Named here, not in the module: the observability module needs the name before the AIOps module exists.
  aiops_webhook_secret = "aiops-webhook"

  aiops_observability_values = concat(
    # Prometheus' remote-write receiver: Tempo's metrics-generator writes the span metrics and the service graph into it
    var.enable_aiops ? [yamlencode({
      prometheus = { prometheusSpec = { enableRemoteWriteReceiver = true } }
    })] : [],
    # Alertmanager: every notification goes to the analyzer (Watchdog still to "null", the chart's own sub-route).
    # The receivers list is replaced, not merged: "null" is repeated, the chart's routes need it.
    local.aiops_analyzer ? [yamlencode({
      alertmanager = {
        alertmanagerSpec = { secrets = [local.aiops_webhook_secret] }
        config = {
          route = { receiver = "aiops-analyzer" }
          receivers = [
            { name = "null" },
            {
              name = "aiops-analyzer"
              webhook_configs = [{
                # The module's Service: analyzer.aiops, port 8080
                url           = "http://analyzer.aiops.svc.cluster.local:8080/alertmanager"
                send_resolved = true # the analyzer sees when an incident ends, too
                http_config = {
                  authorization = {
                    type             = "Bearer"
                    credentials_file = "/etc/alertmanager/secrets/${local.aiops_webhook_secret}/token"
                  }
                }
              }]
            },
          ]
        }
      }
    })] : [],
  )

  # No application may deploy into the AIOps layer's namespace (the GitOps module's deny list)
  aiops_denied_namespaces = var.enable_aiops ? ["aiops"] : []
}

module "aiops" {
  source = "./modules/aiops"
  count  = var.enable_aiops ? 1 : 0

  settings            = var.aiops
  cluster_name        = var.cluster_name
  region              = var.region
  webhook_secret_name = local.aiops_webhook_secret
  # one(): null when observability is off; then this module has no instance either (the validation above)
  monitoring_namespace = one(module.observability[*].namespace)

  # Tempo, Beyla and the alerts run on Karpenter nodes, write into Prometheus and need its CRDs (PrometheusRule).
  # On destroy this module goes first: Tempo's volume is deleted while the EBS CSI driver still runs.
  depends_on = [module.observability]
}

output "aiops_otlp_endpoint" {
  description = "Where an app with the OpenTelemetry SDK sends its traces: OTEL_EXPORTER_OTLP_ENDPOINT (OTLP over HTTP). Apps without the SDK need nothing: Beyla traces them."
  value       = var.enable_aiops ? module.aiops[0].otlp_endpoint : null
}
