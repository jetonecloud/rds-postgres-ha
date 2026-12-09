# AWS Backup on top of the database's own automated backups.
#
# The automated backups give point-in-time recovery for up to 35 days but
# live and die with the instance's settings. This plan adds snapshots that
# are kept longer, survive deletion of the instance, can be locked, and
# can be copied to another region or account.

data "aws_partition" "current" {}

resource "aws_backup_vault" "this" {
  name        = var.name
  kms_key_arn = var.vault_kms_key_arn

  tags = var.tags
}

resource "aws_backup_vault_lock_configuration" "this" {
  count = var.vault_lock == null ? 0 : 1

  backup_vault_name   = aws_backup_vault.this.name
  min_retention_days  = var.vault_lock.min_retention_days
  max_retention_days  = var.vault_lock.max_retention_days
  changeable_for_days = var.vault_lock.changeable_for_days
}

resource "aws_backup_plan" "this" {
  name = var.name

  rule {
    rule_name                = "daily"
    target_vault_name        = aws_backup_vault.this.name
    schedule                 = var.schedule
    start_window             = var.start_window_minutes
    completion_window        = var.completion_window_minutes
    recovery_point_tags      = merge(var.tags, { BackupRule = "daily" })
    enable_continuous_backup = false # PITR stays with RDS; see docs/design.md.

    lifecycle {
      delete_after = var.daily_retention_days
    }

    dynamic "copy_action" {
      for_each = var.copy_destination_vault_arn == null ? [] : [var.copy_destination_vault_arn]
      content {
        destination_vault_arn = copy_action.value
        lifecycle {
          delete_after = var.copy_retention_days
        }
      }
    }
  }

  dynamic "rule" {
    for_each = var.monthly_retention_days > 0 ? [1] : []
    content {
      rule_name                = "monthly"
      target_vault_name        = aws_backup_vault.this.name
      schedule                 = "cron(0 8 1 * ? *)" # 08:00 UTC on the 1st, clear of the daily job
      start_window             = var.start_window_minutes
      completion_window        = var.completion_window_minutes
      recovery_point_tags      = merge(var.tags, { BackupRule = "monthly" })
      enable_continuous_backup = false

      lifecycle {
        delete_after = var.monthly_retention_days
      }

      dynamic "copy_action" {
        for_each = var.copy_destination_vault_arn == null ? [] : [var.copy_destination_vault_arn]
        content {
          destination_vault_arn = copy_action.value
          lifecycle {
            delete_after = var.monthly_retention_days
          }
        }
      }
    }
  }

  tags = var.tags
}

# ---------------------------------------------------------------------------
# IAM role AWS Backup runs as
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["backup.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "this" {
  name               = "${var.name}-backup"
  assume_role_policy = data.aws_iam_policy_document.assume.json

  tags = var.tags
}

# AWS managed policies, maintained by AWS as services change. The backup
# one is what AWS Backup needs to snapshot and copy RDS; the restores one
# lets a restore job run as the same role.
resource "aws_iam_role_policy_attachment" "backup" {
  role       = aws_iam_role.this.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "restores" {
  role       = aws_iam_role.this.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}

resource "aws_backup_selection" "this" {
  name         = var.name
  plan_id      = aws_backup_plan.this.id
  iam_role_arn = aws_iam_role.this.arn
  resources    = var.resource_arns

  depends_on = [aws_iam_role_policy_attachment.backup]
}

# ---------------------------------------------------------------------------
# Notifications (opt-in)
# ---------------------------------------------------------------------------

# BACKUP_JOB_COMPLETED fires for every job, failed or not; the failure is
# in the message's State attribute. Filter on the subscription, see the
# README.
resource "aws_backup_vault_notifications" "this" {
  count = var.notification_topic_arn == null ? 0 : 1

  backup_vault_name   = aws_backup_vault.this.name
  sns_topic_arn       = var.notification_topic_arn
  backup_vault_events = ["BACKUP_JOB_COMPLETED", "COPY_JOB_FAILED", "RESTORE_JOB_COMPLETED"]
}
