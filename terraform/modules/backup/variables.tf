variable "name" {
  description = "Name for the vault, plan, selection and IAM role. Put the environment in it, for example prod-app-db."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9-_]{1,48}$", var.name))
    error_message = "name must be 2-49 characters of letters, digits, hyphens and underscores."
  }
}

variable "resource_arns" {
  description = "ARNs of the RDS instances to back up, usually [module.postgres.arn]."
  type        = list(string)

  validation {
    condition     = length(var.resource_arns) > 0
    error_message = "resource_arns needs at least one ARN."
  }
}

variable "vault_kms_key_arn" {
  description = "KMS key for the backup vault. RDS snapshots keep the database's own key; the vault key matters for copies into this vault. Null uses the AWS managed aws/backup key."
  type        = string
  default     = null
}

variable "schedule" {
  description = "Cron expression (UTC) for the daily backup. The default, 06:00, runs after the postgres module's default backup and maintenance windows, so the jobs do not compete."
  type        = string
  default     = "cron(0 6 * * ? *)"
}

variable "start_window_minutes" {
  description = "How long after the scheduled time a job may start before it is marked as missed."
  type        = number
  default     = 60
}

variable "completion_window_minutes" {
  description = "How long a job may run before AWS Backup cancels it."
  type        = number
  default     = 360
}

variable "daily_retention_days" {
  description = "Days to keep each daily snapshot. These are full snapshots kept beyond the database's own 35-day point-in-time window, and they survive deletion of the instance."
  type        = number
  default     = 35

  validation {
    condition     = var.daily_retention_days >= 1
    error_message = "daily_retention_days must be at least 1."
  }
}

variable "monthly_retention_days" {
  description = "Days to keep the snapshot taken on the 1st of each month. 0 turns monthly backups off."
  type        = number
  default     = 365
}

variable "copy" {
  description = "Copy every backup to a vault in another region or account. Null makes no copies. A copy in another account is the only backup a compromised production account cannot delete; it needs a customer managed key on the database (the postgres module's default) shared with that account. See docs/operations.md. retention_days applies to copies of daily backups; monthly copies keep monthly_retention_days. The vault may be created in the same apply."
  type = object({
    vault_arn      = string
    retention_days = optional(number, 35)
  })
  default = null
}

variable "vault_lock" {
  description = "Lock the vault so recovery points cannot be deleted before min_retention_days, by anyone. Null leaves it unlocked. With changeable_for_days set, the lock becomes permanent (compliance mode) after that many days: not even the root user can remove it or the backups, and you pay for them until they expire. Without it, the lock is governance mode and a principal with backup:DeleteBackupVaultLockConfiguration can remove it."
  type = object({
    min_retention_days  = number
    max_retention_days  = number
    changeable_for_days = optional(number)
  })
  default = null

  validation {
    condition     = var.vault_lock == null || try(var.vault_lock.changeable_for_days == null || var.vault_lock.changeable_for_days >= 3, false)
    error_message = "vault_lock.changeable_for_days must be at least 3 when set."
  }
}

variable "notifications" {
  description = "Send backup, copy and restore job events to sns_topic_arn. The topic's access policy must allow backup.amazonaws.com to publish. Null sends nothing. See the module README for a subscription filter that passes only failures."
  type = object({
    sns_topic_arn = string
  })
  default = null
}

variable "tags" {
  description = "Tags for every resource. Also applied to recovery points."
  type        = map(string)
  default     = {}
}
