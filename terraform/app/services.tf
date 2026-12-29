# ==========================================================================================
# One AWS role per service (C2), with Pod Identity: no static keys anywhere. Each may use only its own queues, as the
# app's list says (docs/before-the-platform.md in the app's repository, "IAM, one role for each service"):
#
#   service           reads (receive, delete, change visibility)   writes (send)        depth (GetQueueAttributes)
#   api               status                                        kitchen              all three, and their dead letters
#   kitchen-worker    kitchen                                       dispatch, status     kitchen and its dead letters
#   dispatch-worker   dispatch                                      status               dispatch and its dead letters
#
# The payment provider and the frontend call no AWS service: no role. The ServiceAccounts come from git in phase D,
# with these names, in the app's namespace; an association may exist before its ServiceAccount does.
# ==========================================================================================

locals {
  # Per service: the queue it reads, the queues it writes to, and the queues whose depth it measures (besides its
  # own). The dead-letter queue of every queue whose depth it measures is measured too.
  services = {
    api = {
      reads   = "status"
      writes  = ["kitchen"]
      watches = ["kitchen", "dispatch"]
    }
    kitchen-worker = {
      reads   = "kitchen"
      writes  = ["dispatch", "status"]
      watches = []
    }
    dispatch-worker = {
      reads   = "dispatch"
      writes  = ["status"]
      watches = []
    }
  }
}

data "aws_iam_policy_document" "service" {
  for_each = local.services

  # Read its one queue: receive a message, delete it when done, hide it longer or give it back.
  statement {
    sid = "ReadItsQueue"
    actions = [
      "sqs:ReceiveMessage",
      "sqs:DeleteMessage",
      "sqs:ChangeMessageVisibility",
      "sqs:GetQueueAttributes",
    ]
    resources = [aws_sqs_queue.this[each.value.reads].arn]
  }

  # Write to the queues of the next steps (through the outbox).
  statement {
    sid       = "WriteTheNextQueues"
    actions   = ["sqs:SendMessage"]
    resources = [for queue in each.value.writes : aws_sqs_queue.this[queue].arn]
  }

  # Measure the depth: its own queue's dead letters, and the queues it watches with theirs (dishpatch_queue_messages).
  statement {
    sid     = "MeasureTheDepth"
    actions = ["sqs:GetQueueAttributes"]
    resources = flatten([
      aws_sqs_queue.dead_letter[each.value.reads].arn,
      [for queue in each.value.watches : [aws_sqs_queue.this[queue].arn, aws_sqs_queue.dead_letter[queue].arn]],
    ])
  }
}

module "service_role" {
  source   = "../modules/pod-identity-role"
  for_each = local.services

  name = "${var.project_name}-${each.key}" # dishpatch-api, dishpatch-kitchen-worker, dishpatch-dispatch-worker

  permissions = {
    policies = {
      queues = data.aws_iam_policy_document.service[each.key].json
    }
  }

  association = {
    cluster_name    = var.cluster_name
    namespace       = local.app_namespace # iam.tf: the project's name
    service_account = each.key            # phase D's ServiceAccounts: api, kitchen-worker, dispatch-worker
  }
}
