output "vault_name" {
  description = "Backup vault name. Recovery points for the database are listed here."
  value       = aws_backup_vault.this.name
}

output "vault_arn" {
  description = "Backup vault ARN."
  value       = aws_backup_vault.this.arn
}

output "plan_id" {
  description = "Backup plan ID."
  value       = aws_backup_plan.this.id
}

output "plan_arn" {
  description = "Backup plan ARN."
  value       = aws_backup_plan.this.arn
}

output "role_arn" {
  description = "IAM role AWS Backup uses for backup, copy and restore jobs. Pass it as --iam-role-arn when starting a restore job."
  value       = aws_iam_role.this.arn
}
