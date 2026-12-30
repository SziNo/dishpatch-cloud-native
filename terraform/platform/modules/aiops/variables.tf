variable "settings" {
  description = "Chart versions, trace retention, Tempo's volume and the general alerts' thresholds (the root's var.aiops)."
  type = object({
    tempo_chart_version   = string
    beyla_chart_version   = string
    trace_retention_hours = number
    tempo_volume_gi       = number
    tempo_memory_limit    = optional(string, "2Gi")
    analyzer_image        = string # "" = no analyzer (the telemetry alone)
    bedrock_model_id      = string
    model_calls_per_hour  = number                  # 0 = the rules alone
    analyzer_lookback     = optional(string, "10m") # evidence collected from this long before the first alert
    alerts = object({
      error_ratio             = number
      latency_p95_seconds     = number
      latency_jump            = number
      min_requests_per_second = number
      for_duration            = string
    })
  })
}

variable "monitoring_namespace" {
  description = "The observability stack's namespace (module.observability): Grafana's data source for Tempo goes there."
  type        = string
}

variable "cluster_name" {
  description = "The EKS cluster (the analyzer's Pod Identity association)."
  type        = string
}

variable "region" {
  description = "The AWS region (the Bedrock inference profile's ARN)."
  type        = string
}

variable "webhook_secret_name" {
  description = "The Secret in the monitoring namespace that holds the analyzer's webhook token for Alertmanager. The root names it, because the root also tells Alertmanager to mount it (aiops.tf)."
  type        = string
}
