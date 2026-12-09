locals {
  engine_major = split(".", var.engine_version)[0]
  family       = "postgres${local.engine_major}"

  # Defaults every database gets. Each one is a decision; docs/design.md
  # has the reasoning. Override any of them through var.parameters.
  default_parameters = {
    # Refuse unencrypted connections, and anything older than TLS 1.2.
    "rds.force_ssl"            = { value = "1", apply_method = "pending-reboot" }
    "ssl_min_protocol_version" = { value = "TLSv1.2", apply_method = "pending-reboot" }

    # Passwords hashed with SCRAM, not MD5.
    "password_encryption" = { value = "scram-sha-256", apply_method = "pending-reboot" }

    # Enough logging to answer "what happened" without logging every row.
    "log_min_duration_statement" = { value = "1000", apply_method = "pending-reboot" } # ms
    "log_statement"              = { value = "ddl", apply_method = "pending-reboot" }
    "log_connections"            = { value = "1", apply_method = "pending-reboot" }
    "log_disconnections"         = { value = "1", apply_method = "pending-reboot" }
    "log_lock_waits"             = { value = "1", apply_method = "pending-reboot" }
    "log_autovacuum_min_duration" = {
      value        = "10000" # ms
      apply_method = "pending-reboot"
    }

    # A session left "idle in transaction" holds locks and blocks vacuum.
    # Ten minutes is generous for any web request or job step.
    "idle_in_transaction_session_timeout" = { value = "600000", apply_method = "pending-reboot" } # ms

    # Per-query statistics, the first thing you look at when it is slow.
    "shared_preload_libraries" = { value = "pg_stat_statements", apply_method = "pending-reboot" }
    "pg_stat_statements.track" = { value = "top", apply_method = "pending-reboot" }
  }

  parameters = merge(local.default_parameters, var.parameters)

  log_exports = ["postgresql", "upgrade"]

  final_snapshot_identifier = "${var.identifier}-final"
}

# ---------------------------------------------------------------------------
# Network
# ---------------------------------------------------------------------------

resource "aws_db_subnet_group" "this" {
  name        = var.identifier
  description = "RDS PostgreSQL ${var.identifier}"
  subnet_ids  = var.subnet_ids

  tags = var.tags
}

# No egress rules: the database starts no connections of its own.
resource "aws_security_group" "this" {
  name_prefix = "${var.identifier}-db-"
  description = "RDS PostgreSQL ${var.identifier}: inbound ${var.port} from listed sources only"
  vpc_id      = var.vpc_id

  tags = merge(var.tags, { Name = "${var.identifier}-db" })

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "from_security_groups" {
  for_each = toset(var.allowed_security_group_ids)

  security_group_id            = aws_security_group.this.id
  description                  = "PostgreSQL from ${each.value}"
  referenced_security_group_id = each.value
  ip_protocol                  = "tcp"
  from_port                    = var.port
  to_port                      = var.port

  tags = var.tags
}

resource "aws_vpc_security_group_ingress_rule" "from_cidrs" {
  for_each = toset(var.allowed_cidr_blocks)

  security_group_id = aws_security_group.this.id
  description       = "PostgreSQL from ${each.value}"
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = var.port
  to_port           = var.port

  tags = var.tags
}

# ---------------------------------------------------------------------------
# Parameter group
# ---------------------------------------------------------------------------

# name_prefix and create_before_destroy: a major version upgrade needs a
# group of the new family, and the old one cannot be deleted while the
# instance still uses it.
resource "aws_db_parameter_group" "this" {
  name_prefix = "${var.identifier}-${local.family}-"
  family      = local.family
  description = "RDS PostgreSQL ${var.identifier} (${local.family})"

  dynamic "parameter" {
    for_each = local.parameters
    content {
      name         = parameter.key
      value        = parameter.value.value
      apply_method = parameter.value.apply_method
    }
  }

  tags = var.tags

  lifecycle {
    create_before_destroy = true
  }
}

# ---------------------------------------------------------------------------
# Logs
# ---------------------------------------------------------------------------

# Created before the instance. Left to RDS, these groups are created on
# first write with no expiry.
resource "aws_cloudwatch_log_group" "this" {
  for_each = toset(local.log_exports)

  name              = "/aws/rds/instance/${var.identifier}/${each.value}"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.log_kms_key_arn

  tags = var.tags
}

# ---------------------------------------------------------------------------
# Instance
# ---------------------------------------------------------------------------

resource "aws_db_instance" "this" {
  identifier     = var.identifier
  engine         = "postgres"
  engine_version = var.engine_version
  instance_class = var.instance_class
  multi_az       = var.multi_az

  allocated_storage     = var.allocated_storage
  max_allocated_storage = var.max_allocated_storage
  storage_type          = "gp3"
  iops                  = var.storage_iops
  storage_throughput    = var.storage_throughput
  storage_encrypted     = true
  kms_key_id            = local.kms_key_arn

  db_name  = var.db_name
  username = var.master_username
  port     = var.port

  # RDS generates the password, stores it in Secrets Manager and rotates
  # it every 7 days. Terraform never sees it, so it is not in state.
  manage_master_user_password         = true
  master_user_secret_kms_key_id       = local.kms_key_arn
  iam_database_authentication_enabled = var.iam_database_authentication

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.this.id]
  publicly_accessible    = false
  ca_cert_identifier     = var.ca_cert_identifier
  parameter_group_name   = aws_db_parameter_group.this.name

  backup_retention_period  = var.backup_retention_days
  backup_window            = var.backup_window
  maintenance_window       = var.maintenance_window
  copy_tags_to_snapshot    = true
  delete_automated_backups = false

  deletion_protection       = var.deletion_protection
  skip_final_snapshot       = var.skip_final_snapshot
  final_snapshot_identifier = var.skip_final_snapshot ? null : local.final_snapshot_identifier

  auto_minor_version_upgrade  = true
  allow_major_version_upgrade = var.allow_major_version_upgrade
  apply_immediately           = var.apply_immediately

  enabled_cloudwatch_logs_exports = local.log_exports

  performance_insights_enabled          = var.performance_insights
  performance_insights_retention_period = var.performance_insights ? 7 : null
  performance_insights_kms_key_id       = var.performance_insights ? local.kms_key_arn : null

  monitoring_interval = var.monitoring_interval
  monitoring_role_arn = var.monitoring_interval > 0 ? aws_iam_role.monitoring[0].arn : null

  tags = var.tags

  lifecycle {
    precondition {
      condition     = var.create_kms_key || var.kms_key_arn != null
      error_message = "Set kms_key_arn when create_kms_key is false."
    }
  }

  # The monitoring role must be able to write before RDS tries to use it.
  depends_on = [aws_cloudwatch_log_group.this, aws_iam_role_policy_attachment.monitoring]
}
