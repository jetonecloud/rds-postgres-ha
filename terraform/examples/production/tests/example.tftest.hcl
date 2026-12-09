# Run with: cd terraform/examples/production && terraform init -backend=false && terraform test
#
# Proves the example plans with the values from terraform.tfvars.example,
# with the alerts topic, the DR vault in the second region, and the
# database created in the same apply.
# No AWS credentials needed.

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "111111111111" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  mock_resource "aws_kms_key" {
    defaults = {
      arn    = "arn:aws:kms:us-east-1:111111111111:key/11111111-2222-3333-4444-555555555555"
      key_id = "11111111-2222-3333-4444-555555555555"
    }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::111111111111:role/prod-app-db-backup" }
  }
  mock_resource "aws_backup_vault" {
    defaults = { arn = "arn:aws:backup:us-east-1:111111111111:backup-vault:prod-app-db" }
  }
  mock_resource "aws_sns_topic" {
    defaults = { arn = "arn:aws:sns:us-east-1:111111111111:prod-app-db-alerts" }
  }
  mock_resource "aws_db_instance" {
    defaults = {
      arn = "arn:aws:rds:us-east-1:111111111111:db:prod-app"
      master_user_secret = [{
        secret_arn    = "arn:aws:secretsmanager:us-east-1:111111111111:secret:rds!db-1111-AbCdEf"
        kms_key_id    = "arn:aws:kms:us-east-1:111111111111:key/11111111-2222-3333-4444-555555555555"
        secret_status = "active"
      }]
    }
  }
}

variables {
  vpc_id                 = "vpc-0123456789abcdef0"
  private_subnet_ids     = ["subnet-0aaaaaaaaaaaaaaaa", "subnet-0bbbbbbbbbbbbbbbb"]
  app_security_group_ids = ["sg-0123456789abcdef0"]
}

mock_provider "aws" {
  alias = "dr"

  mock_data "aws_caller_identity" {
    defaults = { account_id = "111111111111" }
  }
  mock_resource "aws_kms_key" {
    defaults = {
      arn    = "arn:aws:kms:us-west-2:111111111111:key/99999999-8888-7777-6666-555555555555"
      key_id = "99999999-8888-7777-6666-555555555555"
    }
  }
  mock_resource "aws_backup_vault" {
    defaults = { arn = "arn:aws:backup:us-west-2:111111111111:backup-vault:prod-app-db-dr" }
  }
}

run "example_applies_with_alerts_and_dr_copies" {
  command = apply

  variables {
    alert_email = "oncall@example.com"
  }

  assert {
    condition     = aws_sns_topic.alerts.kms_master_key_id == aws_kms_key.alerts.arn
    error_message = "The alerts topic must be encrypted with its own key."
  }

  assert {
    condition     = output.dr_vault_arn == "arn:aws:backup:us-west-2:111111111111:backup-vault:prod-app-db-dr"
    error_message = "The DR vault must be created in the DR region."
  }

  assert {
    condition     = length(aws_sns_topic_subscription.email) == 1
    error_message = "alert_email must subscribe to the topic."
  }
}

run "no_email_no_subscription" {
  command = plan

  assert {
    condition     = length(aws_sns_topic_subscription.email) == 0
    error_message = "Without alert_email nobody is subscribed."
  }
}
