# ---------------------------------------------------------------------------
# Enhanced Monitoring (opt-in)
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "monitoring_assume" {
  count = var.monitoring_interval > 0 ? 1 : 0

  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["monitoring.rds.amazonaws.com"]
    }

    # Only RDS acting for this account can assume the role.
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "monitoring" {
  count = var.monitoring_interval > 0 ? 1 : 0

  name               = "${var.identifier}-rds-monitoring"
  assume_role_policy = data.aws_iam_policy_document.monitoring_assume[0].json

  tags = var.tags
}

# The AWS managed policy: write to the RDSOSMetrics log group, nothing else.
resource "aws_iam_role_policy_attachment" "monitoring" {
  count = var.monitoring_interval > 0 ? 1 : 0

  role       = aws_iam_role.monitoring[0].name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AmazonRDSEnhancedMonitoringRole"
}

# ---------------------------------------------------------------------------
# Alarms and events (only with var.alarms)
# ---------------------------------------------------------------------------

locals {
  # Decided by the object being set, not by the topic ARN: a topic created
  # in the same apply has an unknown ARN, and count cannot depend on it.
  alarms_enabled = var.alarms != null
  alarms         = local.alarms_enabled ? var.alarms : { sns_topic_arn = "", cpu_percent = 0, free_storage_gib = null, freeable_memory_mib = 0 }

  free_storage_threshold_gib = coalesce(
    local.alarms.free_storage_gib,
    max(2, ceil(var.allocated_storage * 0.1)),
  )

  alarm_dimensions = { DBInstanceIdentifier = aws_db_instance.this.identifier }
}

resource "aws_cloudwatch_metric_alarm" "cpu" {
  count = local.alarms_enabled ? 1 : 0

  alarm_name          = "${var.identifier}-rds-cpu-high"
  alarm_description   = "Average CPU above ${local.alarms.cpu_percent}% for 15 minutes on ${var.identifier}."
  namespace           = "AWS/RDS"
  metric_name         = "CPUUtilization"
  dimensions          = local.alarm_dimensions
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 3
  comparison_operator = "GreaterThanThreshold"
  threshold           = local.alarms.cpu_percent
  treat_missing_data  = "missing"
  alarm_actions       = [local.alarms.sns_topic_arn]
  ok_actions          = [local.alarms.sns_topic_arn]

  tags = var.tags
}

resource "aws_cloudwatch_metric_alarm" "free_storage" {
  count = local.alarms_enabled ? 1 : 0

  alarm_name          = "${var.identifier}-rds-free-storage-low"
  alarm_description   = "Free storage below ${local.free_storage_threshold_gib} GiB on ${var.identifier}. With storage autoscaling on, this means it is about to grow or has reached max_allocated_storage."
  namespace           = "AWS/RDS"
  metric_name         = "FreeStorageSpace"
  dimensions          = local.alarm_dimensions
  statistic           = "Minimum"
  period              = 300
  evaluation_periods  = 2
  comparison_operator = "LessThanThreshold"
  threshold           = local.free_storage_threshold_gib * 1024 * 1024 * 1024
  treat_missing_data  = "breaching"
  alarm_actions       = [local.alarms.sns_topic_arn]
  ok_actions          = [local.alarms.sns_topic_arn]

  tags = var.tags
}

resource "aws_cloudwatch_metric_alarm" "freeable_memory" {
  count = local.alarms_enabled ? 1 : 0

  alarm_name          = "${var.identifier}-rds-memory-low"
  alarm_description   = "Freeable memory below ${local.alarms.freeable_memory_mib} MiB for 15 minutes on ${var.identifier}."
  namespace           = "AWS/RDS"
  metric_name         = "FreeableMemory"
  dimensions          = local.alarm_dimensions
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 3
  comparison_operator = "LessThanThreshold"
  threshold           = local.alarms.freeable_memory_mib * 1024 * 1024
  treat_missing_data  = "missing"
  alarm_actions       = [local.alarms.sns_topic_arn]
  ok_actions          = [local.alarms.sns_topic_arn]

  tags = var.tags
}

# RDS tells you about failovers, failures and storage running out through
# events, not metrics. Free.
resource "aws_db_event_subscription" "this" {
  count = local.alarms_enabled ? 1 : 0

  name             = "${var.identifier}-rds-events"
  sns_topic        = local.alarms.sns_topic_arn
  source_type      = "db-instance"
  source_ids       = [aws_db_instance.this.identifier]
  event_categories = ["availability", "deletion", "failover", "failure", "low storage", "maintenance", "recovery", "restoration"]

  tags = var.tags
}
