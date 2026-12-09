output "identifier" {
  description = "RDS instance identifier."
  value       = aws_db_instance.this.identifier
}

output "arn" {
  description = "RDS instance ARN. Pass it to the backup module's resource_arns."
  value       = aws_db_instance.this.arn
}

output "resource_id" {
  description = "RDS resource ID (db-...). Used in rds-db:connect IAM policies for IAM database authentication."
  value       = aws_db_instance.this.resource_id
}

output "address" {
  description = "DNS name of the instance. It follows the primary through a failover; connect to this, never to an IP."
  value       = aws_db_instance.this.address
}

output "port" {
  description = "Port the database listens on."
  value       = aws_db_instance.this.port
}

output "db_name" {
  description = "Name of the database created at launch."
  value       = aws_db_instance.this.db_name
}

output "master_username" {
  description = "Master user name. For the application, create a separate role with only the privileges it needs."
  value       = aws_db_instance.this.username
}

output "master_user_secret_arn" {
  description = "Secrets Manager secret holding the master user name and password, managed and rotated by RDS. Grant secretsmanager:GetSecretValue on it, plus kms:Decrypt on kms_key_arn, to whatever needs it."
  value       = aws_db_instance.this.master_user_secret[0].secret_arn
}

output "security_group_id" {
  description = "The database security group. Add ingress rules to it from outside the module if allowed_security_group_ids does not fit."
  value       = aws_security_group.this.id
}

output "parameter_group_name" {
  description = "Parameter group in use."
  value       = aws_db_parameter_group.this.name
}

output "kms_key_arn" {
  description = "KMS key encrypting storage, snapshots, Performance Insights and the master secret."
  value       = local.kms_key_arn
}

output "subnet_group_name" {
  description = "DB subnet group. The restore drill script and a manual restore reuse it."
  value       = aws_db_subnet_group.this.name
}

output "log_group_names" {
  description = "CloudWatch log groups receiving the postgresql and upgrade logs."
  value       = { for k, g in aws_cloudwatch_log_group.this : k => g.name }
}
