output "address" {
  description = "Database host name. Connect with sslmode=require or stricter."
  value       = module.postgres.address
}

output "port" {
  description = "Database port."
  value       = module.postgres.port
}

output "db_name" {
  description = "Database created at launch."
  value       = module.postgres.db_name
}

output "master_user_secret_arn" {
  description = "Secrets Manager secret with the master user name and password."
  value       = module.postgres.master_user_secret_arn
}

output "backup_vault_name" {
  description = "AWS Backup vault holding the scheduled snapshots."
  value       = module.backup.vault_name
}
