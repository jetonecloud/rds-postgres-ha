# A production database: Multi-AZ, alarms and RDS events to an encrypted
# SNS topic, Enhanced Monitoring, a tuned parameter, and AWS Backup with
# every backup copied to a second region behind a governance-mode lock.

data "aws_caller_identity" "current" {}

# ---------------------------------------------------------------------------
# Alerts topic
# ---------------------------------------------------------------------------

# An encrypted topic needs a customer managed key that the publishing
# services may use. The AWS managed aws/sns key cannot be used by
# CloudWatch alarms, RDS events or AWS Backup.
data "aws_iam_policy_document" "alerts_key" {
  # Key policies, not IAM policies: "*" as the resource means this key,
  # and the root principal delegates to IAM. Checkov reads them as IAM.
  #checkov:skip=CKV_AWS_109:Key policy; "*" is this key
  #checkov:skip=CKV_AWS_111:Key policy; "*" is this key
  #checkov:skip=CKV_AWS_356:Key policy; "*" is this key
  statement {
    sid       = "EnableIAMPolicies"
    actions   = ["kms:*"]
    resources = ["*"] # In a key policy "*" means this key.

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }

  statement {
    sid       = "AllowPublishingServices"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey*"]
    resources = ["*"] # In a key policy "*" means this key.

    principals {
      type        = "Service"
      identifiers = ["cloudwatch.amazonaws.com", "events.rds.amazonaws.com", "backup.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_kms_key" "alerts" {
  description             = "${var.identifier} database alerts topic"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.alerts_key.json
}

resource "aws_sns_topic" "alerts" {
  name              = "${var.identifier}-db-alerts"
  kms_master_key_id = aws_kms_key.alerts.arn
}

data "aws_iam_policy_document" "alerts_topic" {
  statement {
    sid       = "AllowPublishingServices"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alerts.arn]

    principals {
      type        = "Service"
      identifiers = ["cloudwatch.amazonaws.com", "events.rds.amazonaws.com", "backup.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_sns_topic_policy" "alerts" {
  arn    = aws_sns_topic.alerts.arn
  policy = data.aws_iam_policy_document.alerts_topic.json
}

resource "aws_sns_topic_subscription" "email" {
  count = var.alert_email == null ? 0 : 1

  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email

  # Backup notifications arrive for every job. Only pass the ones that did
  # not complete; alarms and RDS events have no State attribute and are
  # passed through by the "exists: false" branch.
  filter_policy_scope = "MessageAttributes"
  filter_policy = jsonencode({
    State = [{ "anything-but" = "COMPLETED" }, { exists = false }]
  })
}

# ---------------------------------------------------------------------------
# Database
# ---------------------------------------------------------------------------

module "postgres" {
  source = "../../modules/postgres"

  identifier                 = var.identifier
  vpc_id                     = var.vpc_id
  subnet_ids                 = var.private_subnet_ids
  allowed_security_group_ids = var.app_security_group_ids

  instance_class        = var.instance_class
  allocated_storage     = var.allocated_storage
  max_allocated_storage = var.max_allocated_storage

  backup_retention_days = 35
  monitoring_interval   = 60
  alarms                = { sns_topic_arn = aws_sns_topic.alerts.arn }

  # An example override. Size work_mem to your queries and instance.
  parameters = {
    work_mem = { value = "16384", apply_method = "immediate" } # KiB
  }

  depends_on = [aws_sns_topic_policy.alerts]
}

# ---------------------------------------------------------------------------
# Backups, copied to the DR region
# ---------------------------------------------------------------------------

resource "aws_kms_key" "dr_vault" {
  provider = aws.dr

  description             = "${var.identifier} database backup copies"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.dr_vault_key.json
}

data "aws_iam_policy_document" "dr_vault_key" {
  # Key policies, not IAM policies: "*" as the resource means this key,
  # and the root principal delegates to IAM. Checkov reads them as IAM.
  #checkov:skip=CKV_AWS_109:Key policy; "*" is this key
  #checkov:skip=CKV_AWS_111:Key policy; "*" is this key
  #checkov:skip=CKV_AWS_356:Key policy; "*" is this key
  statement {
    sid       = "EnableIAMPolicies"
    actions   = ["kms:*"]
    resources = ["*"] # In a key policy "*" means this key.

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }
}

resource "aws_backup_vault" "dr" {
  provider = aws.dr

  name        = "${var.identifier}-db-dr"
  kms_key_arn = aws_kms_key.dr_vault.arn
}

module "backup" {
  source = "../../modules/backup"

  name          = "${var.identifier}-db"
  resource_arns = [module.postgres.arn]

  copy = {
    vault_arn      = aws_backup_vault.dr.arn
    retention_days = 35
  }

  # Governance mode: recovery points cannot be deleted early except by a
  # principal allowed backup:DeleteBackupVaultLockConfiguration. Add
  # changeable_for_days only once you are sure; compliance mode is final.
  vault_lock = {
    min_retention_days = 7
    max_retention_days = 400
  }

  notifications = { sns_topic_arn = aws_sns_topic.alerts.arn }
}
