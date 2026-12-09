# One customer managed key per database, unless you bring your own.
#
# Why not the free aws/rds key: an AWS managed key cannot be shared with
# another account, so neither can snapshots encrypted with it. Copying
# backups to a separate account -- the copy a compromised production
# account cannot delete -- needs a customer managed key from the start.
# Re-encrypting a live database later means a snapshot, a copy and a
# restore.

data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

locals {
  create_kms_key = var.kms_key_arn == null
  kms_key_arn    = local.create_kms_key ? aws_kms_key.this[0].arn : var.kms_key_arn
}

# The default key policy: the account administers the key and IAM
# policies decide who may use it. RDS, Secrets Manager and Performance
# Insights use it through grants created on behalf of the caller, so
# they need no statement of their own.
# https://docs.aws.amazon.com/kms/latest/developerguide/key-policy-default.html
data "aws_iam_policy_document" "kms" {
  count = local.create_kms_key ? 1 : 0

  statement {
    sid       = "EnableIAMPolicies"
    actions   = ["kms:*"]
    resources = ["*"] # In a key policy "*" means this key.

    principals {
      type        = "AWS"
      identifiers = ["arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }
}

resource "aws_kms_key" "this" {
  count = local.create_kms_key ? 1 : 0

  description             = "RDS PostgreSQL ${var.identifier}: storage, snapshots, Performance Insights and master password"
  enable_key_rotation     = true
  deletion_window_in_days = var.kms_key_deletion_window_days
  policy                  = data.aws_iam_policy_document.kms[0].json

  tags = var.tags
}

resource "aws_kms_alias" "this" {
  count = local.create_kms_key ? 1 : 0

  name          = "alias/rds/${var.identifier}"
  target_key_id = aws_kms_key.this[0].key_id
}
