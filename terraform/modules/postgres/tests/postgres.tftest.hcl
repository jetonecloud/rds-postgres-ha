# Run with: cd terraform/modules/postgres && terraform init -backend=false && terraform test
#
# No AWS credentials needed: the provider is mocked. These assert the
# claims the README makes about the defaults.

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

  # OpenTofu fills computed attributes with random strings, and the
  # provider checks that ARNs look like ARNs.
  mock_resource "aws_kms_key" {
    defaults = {
      arn    = "arn:aws:kms:us-east-1:111111111111:key/11111111-2222-3333-4444-555555555555"
      key_id = "11111111-2222-3333-4444-555555555555"
    }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::111111111111:role/prod-app-rds-monitoring" }
  }
  mock_resource "aws_db_instance" {
    defaults = {
      arn         = "arn:aws:rds:us-east-1:111111111111:db:prod-app"
      resource_id = "db-ABCDEFGHIJKLMNOPQRSTUVWXYZ"
      master_user_secret = [{
        secret_arn    = "arn:aws:secretsmanager:us-east-1:111111111111:secret:rds!db-1111-AbCdEf"
        kms_key_id    = "arn:aws:kms:us-east-1:111111111111:key/11111111-2222-3333-4444-555555555555"
        secret_status = "active"
      }]
    }
  }
}

variables {
  identifier                 = "prod-app"
  vpc_id                     = "vpc-0123456789abcdef0"
  subnet_ids                 = ["subnet-0aaaaaaaaaaaaaaaa", "subnet-0bbbbbbbbbbbbbbbb"]
  allowed_security_group_ids = ["sg-0123456789abcdef0"]
}

run "defaults_are_multi_az_private_and_encrypted" {
  command = apply

  assert {
    condition     = aws_db_instance.this.multi_az
    error_message = "Multi-AZ must be on by default."
  }

  assert {
    condition     = !aws_db_instance.this.publicly_accessible
    error_message = "The database must never be publicly accessible."
  }

  assert {
    condition     = aws_db_instance.this.storage_encrypted && aws_db_instance.this.kms_key_id == aws_kms_key.this[0].arn
    error_message = "Storage must be encrypted with the module's customer managed key."
  }

  assert {
    condition     = aws_kms_key.this[0].enable_key_rotation && aws_kms_key.this[0].deletion_window_in_days == 30
    error_message = "The created key must rotate and keep the longest deletion window."
  }

  assert {
    condition     = aws_db_instance.this.performance_insights_kms_key_id == aws_kms_key.this[0].arn && aws_db_instance.this.master_user_secret_kms_key_id == aws_kms_key.this[0].arn
    error_message = "Performance Insights and the master secret must use the same customer managed key."
  }

  assert {
    condition     = aws_db_instance.this.storage_type == "gp3" && aws_db_instance.this.max_allocated_storage == 100
    error_message = "Storage must be gp3 with autoscaling up to 100 GiB by default."
  }

  assert {
    condition     = aws_db_instance.this.ca_cert_identifier == "rds-ca-rsa2048-g1"
    error_message = "The server certificate CA must be pinned."
  }
}

run "no_password_in_state" {
  command = apply

  assert {
    condition     = aws_db_instance.this.manage_master_user_password
    error_message = "RDS must manage the master password in Secrets Manager."
  }

  assert {
    condition     = aws_db_instance.this.password == null && aws_db_instance.this.password_wo == null
    error_message = "No password may be passed through Terraform."
  }

  assert {
    condition     = startswith(output.master_user_secret_arn, "arn:aws:secretsmanager:")
    error_message = "The master secret ARN must be exposed as an output."
  }
}

run "destroy_and_data_loss_are_guarded" {
  command = apply

  assert {
    condition     = aws_db_instance.this.deletion_protection
    error_message = "Deletion protection must be on by default."
  }

  assert {
    condition     = !aws_db_instance.this.skip_final_snapshot && aws_db_instance.this.final_snapshot_identifier == "prod-app-final"
    error_message = "A final snapshot must be taken on delete."
  }

  assert {
    condition     = aws_db_instance.this.backup_retention_period == 14 && !aws_db_instance.this.delete_automated_backups
    error_message = "Automated backups must be kept 14 days and outlive the instance."
  }

  assert {
    condition     = aws_db_instance.this.copy_tags_to_snapshot
    error_message = "Tags must be copied to snapshots."
  }

  assert {
    condition     = !aws_db_instance.this.allow_major_version_upgrade && !aws_db_instance.this.apply_immediately
    error_message = "Major upgrades and immediate changes must be opt-in."
  }
}

run "parameter_group_enforces_tls_and_logging" {
  command = apply

  assert {
    condition     = aws_db_parameter_group.this.family == "postgres17"
    error_message = "The family must follow the major version."
  }

  assert {
    condition     = one([for p in aws_db_parameter_group.this.parameter : p.value if p.name == "rds.force_ssl"]) == "1"
    error_message = "rds.force_ssl must be 1."
  }

  assert {
    condition     = one([for p in aws_db_parameter_group.this.parameter : p.value if p.name == "ssl_min_protocol_version"]) == "TLSv1.2"
    error_message = "TLS 1.2 must be the minimum."
  }

  assert {
    condition     = one([for p in aws_db_parameter_group.this.parameter : p.value if p.name == "log_statement"]) == "ddl"
    error_message = "Schema changes must be logged."
  }

  assert {
    condition     = aws_db_instance.this.parameter_group_name == aws_db_parameter_group.this.name
    error_message = "The instance must use the module's parameter group."
  }
}

run "network_is_closed_except_listed_sources" {
  command = apply

  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.from_security_groups) == 1 && aws_vpc_security_group_ingress_rule.from_security_groups["sg-0123456789abcdef0"].from_port == 5432
    error_message = "Only the listed security group may connect, on 5432."
  }

  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.from_cidrs) == 0
    error_message = "No CIDR may connect by default."
  }
}

run "logs_have_retention_and_exist_first" {
  command = apply

  assert {
    condition     = toset(aws_db_instance.this.enabled_cloudwatch_logs_exports) == toset(["postgresql", "upgrade"])
    error_message = "postgresql and upgrade logs must be exported."
  }

  assert {
    condition     = aws_cloudwatch_log_group.this["postgresql"].name == "/aws/rds/instance/prod-app/postgresql" && aws_cloudwatch_log_group.this["postgresql"].retention_in_days == 30
    error_message = "The log group must match the name RDS writes to and have a retention period."
  }
}

run "nothing_billed_extra_by_default" {
  command = apply

  assert {
    condition     = length(aws_iam_role.monitoring) == 0 && aws_db_instance.this.monitoring_interval == 0
    error_message = "Enhanced Monitoring must be off by default."
  }

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.cpu) == 0 && length(aws_db_event_subscription.this) == 0
    error_message = "No alarms or event subscription unless asked for."
  }

  assert {
    condition     = aws_db_instance.this.performance_insights_enabled && aws_db_instance.this.performance_insights_retention_period == 7
    error_message = "Performance Insights must be on, at the free 7-day retention."
  }
}

run "own_kms_key_is_used_and_none_created" {
  command = apply

  variables {
    create_kms_key = false
    kms_key_arn    = "arn:aws:kms:us-east-1:111111111111:key/99999999-8888-7777-6666-555555555555"
  }

  assert {
    condition     = length(aws_kms_key.this) == 0
    error_message = "No key may be created when one is passed."
  }

  assert {
    condition     = aws_db_instance.this.kms_key_id == var.kms_key_arn && output.kms_key_arn == var.kms_key_arn
    error_message = "The passed key must encrypt the database."
  }
}

run "parameters_merge_over_defaults" {
  command = apply

  variables {
    engine_version = "16.4"
    parameters = {
      idle_in_transaction_session_timeout = { value = "60000" }
      work_mem                            = { value = "16384", apply_method = "immediate" }
    }
  }

  assert {
    condition     = aws_db_parameter_group.this.family == "postgres16"
    error_message = "A minor version must still map to its major family."
  }

  assert {
    condition     = one([for p in aws_db_parameter_group.this.parameter : p.value if p.name == "idle_in_transaction_session_timeout"]) == "60000"
    error_message = "A passed parameter must override the default."
  }

  assert {
    condition     = one([for p in aws_db_parameter_group.this.parameter : p.apply_method if p.name == "work_mem"]) == "immediate"
    error_message = "A passed parameter must be added with its apply_method."
  }

  assert {
    condition     = one([for p in aws_db_parameter_group.this.parameter : p.value if p.name == "rds.force_ssl"]) == "1"
    error_message = "Defaults not overridden must stay."
  }
}

run "alarms_and_events_with_a_topic" {
  command = apply

  variables {
    alarms              = { sns_topic_arn = "arn:aws:sns:us-east-1:111111111111:alerts" }
    allocated_storage   = 100
    monitoring_interval = 60
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.free_storage[0].threshold == 10 * 1024 * 1024 * 1024
    error_message = "The storage alarm must default to 10% of allocated storage."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.cpu[0].alarm_actions == toset(["arn:aws:sns:us-east-1:111111111111:alerts"])
    error_message = "Alarms must notify the topic."
  }

  assert {
    condition     = contains(aws_db_event_subscription.this[0].event_categories, "failover")
    error_message = "Failovers must be reported."
  }

  assert {
    condition     = aws_db_instance.this.monitoring_role_arn == aws_iam_role.monitoring[0].arn
    error_message = "Enhanced Monitoring must use the module's role."
  }
}

run "open_to_the_internet_is_rejected" {
  command = plan

  variables {
    allowed_cidr_blocks = ["0.0.0.0/0"]
  }

  expect_failures = [var.allowed_cidr_blocks]
}

run "no_backups_is_rejected" {
  command = plan

  variables {
    backup_retention_days = 0
  }

  expect_failures = [var.backup_retention_days]
}

run "single_subnet_is_rejected" {
  command = plan

  variables {
    subnet_ids = ["subnet-0aaaaaaaaaaaaaaaa"]
  }

  expect_failures = [var.subnet_ids]
}

run "no_key_at_all_is_rejected" {
  command = plan

  variables {
    create_kms_key = false
  }

  expect_failures = [aws_db_instance.this]
}

run "custom_alarm_thresholds" {
  command = apply

  variables {
    alarms = {
      sns_topic_arn    = "arn:aws:sns:us-east-1:111111111111:alerts"
      cpu_percent      = 60
      free_storage_gib = 5
    }
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.cpu[0].threshold == 60 && aws_cloudwatch_metric_alarm.free_storage[0].threshold == 5 * 1024 * 1024 * 1024
    error_message = "Passed thresholds must be used."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.freeable_memory[0].threshold == 256 * 1024 * 1024
    error_message = "Thresholds not passed must keep their defaults."
  }
}
