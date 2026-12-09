# backup

AWS Backup for the database: a vault, a daily and a monthly rule, an
optional copy to another region or account, an optional vault lock, and
the IAM role the jobs run as.

```hcl
module "backup" {
  source = "github.com/jetonecloud/rds-postgres-ha//terraform/modules/backup?ref=<commit-sha>"

  name          = "prod-app-db"
  resource_arns = [module.postgres.arn]
}
```

## Why on top of RDS automated backups

The `postgres` module already keeps automated backups with
point-in-time recovery, up to 35 days. They cover "someone dropped a
table at 14:02". They do not cover:

- anything older than 35 days (an auditor, a slow-burning data bug);
- a deleted instance once its automated backups expire;
- a region outage, or an attacker with admin rights in the account.

This module covers those with snapshots on a schedule, kept for as long
as you set, optionally copied out and optionally locked.

## Behaviour worth knowing

- **Point-in-time recovery stays with RDS.** The rules set
  `enable_continuous_backup = false`. Turning it on hands PITR for the
  instance to AWS Backup and makes the RDS retention setting a lie.
- **RDS snapshots keep the database's key**, not the vault key. The vault
  key is used for copies arriving in this vault.
- **Copies to another account need the database's customer managed key
  shared with that account** (the `postgres` module creates one by
  default). With the AWS managed `aws/rds` key, cross-account copy is
  impossible.
- **A compliance-mode vault lock is permanent.** Once
  `changeable_for_days` passes, nobody can shorten retention or delete a
  recovery point early, including the root user and AWS Support. Start
  with governance mode (leave `changeable_for_days` out).
- **Notifications are every job, failed or not.** `BACKUP_JOB_COMPLETED`
  is the only non-deprecated event for job results. Put this filter
  policy on the email or chat subscription to see only the bad ones:

  ```json
  { "State": [{ "anything-but": "COMPLETED" }] }
  ```

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| name | Name for the vault, plan, selection and IAM role. Put the environment in it, for example prod-app-db. | `string` | n/a | yes |
| resource\_arns | ARNs of the RDS instances to back up, usually [module.postgres.arn]. | `list(string)` | n/a | yes |
| completion\_window\_minutes | How long a job may run before AWS Backup cancels it. | `number` | `360` | no |
| copy | Copy every backup to a vault in another region or account. Null makes no copies. A copy in another account is the only backup a compromised production account cannot delete; it needs a customer managed key on the database (the postgres module's default) shared with that account. See docs/operations.md. retention\_days applies to copies of daily backups; monthly copies keep monthly\_retention\_days. The vault may be created in the same apply. | `object({ vault_arn = string, retention_days = optional(number, 35) })` | `null` | no |
| daily\_retention\_days | Days to keep each daily snapshot. These are full snapshots kept beyond the database's own 35-day point-in-time window, and they survive deletion of the instance. | `number` | `35` | no |
| monthly\_retention\_days | Days to keep the snapshot taken on the 1st of each month. 0 turns monthly backups off. | `number` | `365` | no |
| notifications | Send backup, copy and restore job events to sns\_topic\_arn. The topic's access policy must allow backup.amazonaws.com to publish. Null sends nothing. See the module README for a subscription filter that passes only failures. | `object({ sns_topic_arn = string })` | `null` | no |
| schedule | Cron expression (UTC) for the daily backup. The default, 06:00, runs after the postgres module's default backup and maintenance windows, so the jobs do not compete. | `string` | `"cron(0 6 * * ? *)"` | no |
| start\_window\_minutes | How long after the scheduled time a job may start before it is marked as missed. | `number` | `60` | no |
| tags | Tags for every resource. Also applied to recovery points. | `map(string)` | `{}` | no |
| vault\_kms\_key\_arn | KMS key for the backup vault. RDS snapshots keep the database's own key; the vault key matters for copies into this vault. Null uses the AWS managed aws/backup key. | `string` | `null` | no |
| vault\_lock | Lock the vault so recovery points cannot be deleted before min\_retention\_days, by anyone. Null leaves it unlocked. With changeable\_for\_days set, the lock becomes permanent (compliance mode) after that many days: not even the root user can remove it or the backups, and you pay for them until they expire. Without it, the lock is governance mode and a principal with backup:DeleteBackupVaultLockConfiguration can remove it. | `object({ min_retention_days = number, max_retention_days = number, changeable_for_days = optional(number) })` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| plan\_arn | Backup plan ARN. |
| plan\_id | Backup plan ID. |
| role\_arn | IAM role AWS Backup uses for backup, copy and restore jobs. Pass it as --iam-role-arn when starting a restore job. |
| vault\_arn | Backup vault ARN. |
| vault\_name | Backup vault name. Recovery points for the database are listed here. |
<!-- END_TF_DOCS -->
