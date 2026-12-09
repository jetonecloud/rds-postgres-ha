# Run with: cd terraform/modules/backup && terraform init -backend=false && terraform test
#
# No AWS credentials needed: the provider is mocked.

mock_provider "aws" {
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::111111111111:role/prod-app-db-backup" }
  }
  mock_resource "aws_backup_vault" {
    defaults = { arn = "arn:aws:backup:us-east-1:111111111111:backup-vault:prod-app-db" }
  }
}

variables {
  name          = "prod-app-db"
  resource_arns = ["arn:aws:rds:us-east-1:111111111111:db:prod-app"]
}

run "defaults_daily_and_monthly_without_copy_or_lock" {
  command = apply

  assert {
    condition     = length(aws_backup_plan.this.rule) == 2
    error_message = "There must be a daily and a monthly rule by default."
  }

  assert {
    condition     = one([for r in aws_backup_plan.this.rule : r.lifecycle[0].delete_after if r.rule_name == "daily"]) == 35
    error_message = "Daily snapshots must be kept 35 days."
  }

  assert {
    condition     = one([for r in aws_backup_plan.this.rule : r.lifecycle[0].delete_after if r.rule_name == "monthly"]) == 365
    error_message = "Monthly snapshots must be kept a year."
  }

  assert {
    condition     = alltrue([for r in aws_backup_plan.this.rule : !r.enable_continuous_backup])
    error_message = "Point-in-time recovery must stay with RDS."
  }

  assert {
    condition     = alltrue([for r in aws_backup_plan.this.rule : length(r.copy_action) == 0])
    error_message = "No copies without a destination."
  }

  assert {
    condition     = length(aws_backup_vault_lock_configuration.this) == 0 && length(aws_backup_vault_notifications.this) == 0
    error_message = "Lock and notifications must be opt-in."
  }

  assert {
    condition     = aws_backup_selection.this.resources == toset(var.resource_arns) && aws_backup_selection.this.iam_role_arn == aws_iam_role.this.arn
    error_message = "The selection must cover the database and run as the module's role."
  }
}

run "copies_go_to_the_destination" {
  command = apply

  variables {
    copy = {
      vault_arn      = "arn:aws:backup:us-west-2:111111111111:backup-vault:prod-app-db-dr"
      retention_days = 14
    }
  }

  assert {
    condition     = alltrue([for r in aws_backup_plan.this.rule : one(r.copy_action).destination_vault_arn == var.copy.vault_arn])
    error_message = "Every rule must copy to the destination vault."
  }

  assert {
    condition     = one([for r in aws_backup_plan.this.rule : one(r.copy_action).lifecycle[0].delete_after if r.rule_name == "daily"]) == 14
    error_message = "Daily copies must use copy_retention_days."
  }
}

run "monthly_can_be_turned_off" {
  command = apply

  variables {
    monthly_retention_days = 0
  }

  assert {
    condition     = length(aws_backup_plan.this.rule) == 1
    error_message = "monthly_retention_days = 0 must remove the monthly rule."
  }
}

run "governance_lock_and_notifications" {
  command = apply

  variables {
    vault_lock    = { min_retention_days = 7, max_retention_days = 400 }
    notifications = { sns_topic_arn = "arn:aws:sns:us-east-1:111111111111:backup-events" }
  }

  assert {
    condition     = aws_backup_vault_lock_configuration.this[0].min_retention_days == 7 && aws_backup_vault_lock_configuration.this[0].changeable_for_days == null
    error_message = "A lock without changeable_for_days must be governance mode."
  }

  assert {
    condition     = contains(aws_backup_vault_notifications.this[0].backup_vault_events, "COPY_JOB_FAILED")
    error_message = "Failed copies must be notified."
  }
}

run "compliance_lock_needs_a_cooling_off_period" {
  command = plan

  variables {
    vault_lock = { min_retention_days = 7, max_retention_days = 400, changeable_for_days = 1 }
  }

  expect_failures = [var.vault_lock]
}
