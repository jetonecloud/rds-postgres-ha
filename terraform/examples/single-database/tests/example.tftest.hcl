# Run with: cd terraform/examples/single-database && terraform init -backend=false && terraform test
#
# Proves the example plans with the values from terraform.tfvars.example.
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
    defaults = { arn = "arn:aws:iam::111111111111:role/staging-app-db-backup" }
  }
  mock_resource "aws_backup_vault" {
    defaults = { arn = "arn:aws:backup:us-east-1:111111111111:backup-vault:staging-app-db" }
  }
  mock_resource "aws_db_instance" {
    defaults = {
      arn = "arn:aws:rds:us-east-1:111111111111:db:staging-app"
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

run "example_applies_and_backs_up_the_database" {
  command = apply

  assert {
    condition     = module.postgres.identifier == "staging-app"
    error_message = "The database must take the example identifier."
  }

  assert {
    condition     = startswith(output.master_user_secret_arn, "arn:aws:secretsmanager:")
    error_message = "The example must expose the master secret ARN."
  }

  assert {
    condition     = output.backup_vault_name == "staging-app-db"
    error_message = "The backup vault must be named after the database."
  }
}
