# ==========================================================================================
# The queues of an order (C2): kitchen, dispatch and status, each with its dead-letter queue, as the local stack has
# them (apps/dishpatch/queues/elasticmq.conf):
#
#   api ──kitchen──► kitchen-worker ──dispatch──► dispatch-worker
#    ▲                    │                            │
#    └──────status────────┴────────────status──────────┘
#
# A message not deleted in 30 seconds comes back (its worker died); after 5 receives it goes to the dead-letter queue.
# The services get the URLs from dishpatch/config (secrets.tf), and each may use only its own queues (services.tf).
# ==========================================================================================

locals {
  queues = toset(["kitchen", "dispatch", "status"])
}

# ---------- The dead-letter queues ----------
resource "aws_sqs_queue" "dead_letter" {
  for_each = local.queues

  name = "${var.project_name}-${each.key}-dlq" # dishpatch-kitchen-dlq: the same names as locally

  # 14 days, the longest SQS allows: a dead letter is evidence, kept long enough to be looked at.
  message_retention_seconds = 1209600

  # Encrypted at rest with SQS's own key: free, and no KMS rights needed for the services.
  sqs_managed_sse_enabled = true
}

# ---------- The queues ----------
resource "aws_sqs_queue" "this" {
  for_each = local.queues

  name = "${var.project_name}-${each.key}" # dishpatch-kitchen

  # A received message is hidden this long: if its worker does not delete it in time, it comes back (the worker died).
  visibility_timeout_seconds = 30
  # 4 days (the SQS default, written out): an order waits at most minutes, a message older than this is lost anyway.
  message_retention_seconds = 345600
  # 0: the services ask with their own wait (WaitTimeSeconds, 5 seconds): the queue adds none.
  receive_wait_time_seconds = 0

  sqs_managed_sse_enabled = true

  # After 5 receives without a delete, to the dead-letter queue: a bad message does not block the others for ever.
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dead_letter[each.key].arn
    maxReceiveCount     = 5
  })
}

# Only its own queue may send dead letters to a dead-letter queue (by default any queue of the account could).
resource "aws_sqs_queue_redrive_allow_policy" "dead_letter" {
  for_each = local.queues

  queue_url = aws_sqs_queue.dead_letter[each.key].id

  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [aws_sqs_queue.this[each.key].arn]
  })
}
