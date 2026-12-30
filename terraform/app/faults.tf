# ==========================================================================================
# The faults ConfigMap: the switches of the app's failures on purpose (phase E's scenarios).
#
# Every service starts with DISHPATCH_FAULTS_ENABLED=true and reads /etc/dishpatch/faults/faults.json from this
# ConfigMap; without the file it stops at once ("DISHPATCH_FAULTS_FILE names a file that does not exist"), so the
# ConfigMap must exist before the first pod starts. It is NOT in git on purpose: the scenarios change it, and a change
# in git would show the truth in Argo CD's change feed, which the analyzer reads (k8s/apps/dishpatch says why).
#
# So Terraform makes it, empty ({}), and never touches its contents again (ignore_changes): scripts/dishpatch-fault.sh
# and dishpatch-scenario.sh write it. Argo CD does not know it, the teardown deletes it with this root.
# The live session (2026-12-30) found the gap: it was made by dishpatch-prepare.sh, after the first sync, and all
# eight pods crashed until then.
# ==========================================================================================

# The namespace is made by Argo CD (the ApplicationSet, from k8s/apps/dishpatch), a minute or so after the platform
# root: wait for it, up to 10 minutes. kubectl is already needed by apply-all.sh, which points it at this cluster.
resource "terraform_data" "app_namespace_ready" {
  input = local.app_namespace

  provisioner "local-exec" {
    command = <<-EOT
      for i in $(seq 1 60); do
        kubectl get namespace ${local.app_namespace} > /dev/null 2>&1 && exit 0
        sleep 10
      done
      echo "the namespace ${local.app_namespace} did not appear in 10 minutes: is GitOps on, and Argo CD synced?" >&2
      exit 1
    EOT
  }
}

resource "kubernetes_config_map_v1" "faults" {
  metadata {
    name = "faults"
    # The name itself, known at plan time; the wait comes from depends_on below. Not the wait's output: a value
    # unknown until apply would force a replacement whenever the wait is new (the import into the live build
    # showed it: "namespace ... forces replacement").
    namespace = local.app_namespace
  }

  # The app's own empty file ({}): the same start as locally (compose.yaml)
  data = {
    "faults.json" = file("${path.module}/../../apps/dishpatch/faults/faults.json")
  }

  lifecycle {
    ignore_changes = [data] # the scenarios own the contents from here on
  }

  depends_on = [terraform_data.app_namespace_ready]
}
