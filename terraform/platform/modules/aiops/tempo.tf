# ==========================================================================================
# Tempo: the trace store, in its smallest form (one pod, the traces on its gp3 volume, like Loki).
# It receives OTLP (from Beyla, and from apps with the OpenTelemetry SDK) on 4317 (gRPC) and 4318 (HTTP).
# Its metrics-generator turns the spans into metrics and writes them into Prometheus (remote write: the root
# turns Prometheus' receiver on through the observability module's extra_values, see the root's aiops.tf).
# Static values: values/tempo.yaml. The chart moved to grafana-community in 2026 (the grafana repo has it frozen).
# ==========================================================================================

resource "helm_release" "tempo" {
  name       = "tempo" # the Service's name too: local.tempo_service
  repository = "https://grafana-community.github.io/helm-charts"
  chart      = "tempo"
  version    = var.settings.tempo_chart_version
  namespace  = kubernetes_namespace_v1.this.metadata[0].name

  values = [file("${path.module}/values/tempo.yaml")]

  set = [
    { name = "tempo.retention", value = "${var.settings.trace_retention_hours}h" },
    { name = "persistence.size", value = "${var.settings.tempo_volume_gi}Gi" },
    { name = "tempo.resources.limits.memory", value = var.settings.tempo_memory_limit },
    { name = "tempo.metricsGenerator.remoteWriteUrl", value = local.prometheus_write },
  ]

  timeout = 900 # like Loki: a Karpenter node may have to start first
}
