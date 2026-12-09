output "address" {
  description = "Database host name. Connect with sslmode=require or stricter."
  value       = module.postgres.address
}

output "port" {
  description = "Database port."
  value       = module.postgres.port
}

output "master_user_secret_arn" {
  description = "Secrets Manager secret with the master user name and password."
  value       = module.postgres.master_user_secret_arn
}

output "resource_id" {
  description = "RDS resource ID, for rds-db:connect policies."
  value       = module.postgres.resource_id
}

output "alerts_topic_arn" {
  description = "SNS topic receiving alarms, RDS events and backup job results. Subscribe your paging or chat integration."
  value       = aws_sns_topic.alerts.arn
}

output "backup_vault_name" {
  description = "AWS Backup vault in the primary region."
  value       = module.backup.vault_name
}

output "dr_vault_arn" {
  description = "AWS Backup vault in the DR region holding the copies."
  value       = aws_backup_vault.dr.arn
}
