# postgres

One RDS for PostgreSQL instance, Multi-AZ, with everything around it that
you would otherwise add after the first scare: a customer managed KMS key,
a parameter group that refuses plaintext connections, a password nobody
has seen, a private security group, log groups with a retention period,
and optional alarms.

```hcl
module "postgres" {
  source = "github.com/jetonecloud/rds-postgres-ha//terraform/modules/postgres?ref=<commit-sha>"

  identifier                 = "prod-app"
  vpc_id                     = var.vpc_id
  subnet_ids                 = var.private_subnet_ids
  allowed_security_group_ids = [var.app_security_group_id]

  alarms = { sns_topic_arn = aws_sns_topic.alerts.arn }
}
```

## Behaviour worth knowing

- **The password is never in Terraform state.** RDS generates it, stores
  it in Secrets Manager (`master_user_secret_arn`), encrypts it with the
  database key and rotates it every 7 days. Applications should read it
  at startup and on authentication failure, not once at deploy time.
- **Plain-text connections are refused.** `rds.force_ssl = 1` and
  `ssl_min_protocol_version = TLSv1.2`. A client with `sslmode=disable`
  gets an error, not a connection.
- **Parameters default to `pending-reboot`.** On a new instance they are
  in force from the start. A later change shows as "pending-reboot" in
  the console until the instance reboots or fails over. Set
  `apply_method = "immediate"` for dynamic parameters you want now.
- **The standby is not readable.** Multi-AZ here is the instance kind: a
  synchronous standby that takes over in one to two minutes. It does not
  serve reads. See [`docs/limitations.md`](../../../docs/limitations.md).
- **Deletion protection is on and a final snapshot is taken.** Destroying
  takes two applies on purpose: one with `deletion_protection = false`,
  then the destroy.
- **Automated backups outlive the instance** (`delete_automated_backups =
  false`) until their retention runs out, so a deleted database can still
  be restored to a point in time for a while.
- **Major version upgrades are blocked** until you set
  `allow_major_version_upgrade`. The parameter group is created per
  family with `create_before_destroy`, so a `17` to `18` change swaps it
  cleanly. Read [`docs/operations.md`](../../../docs/operations.md) first.
- **Alarms and events need `alarms`.** Without it you get none.
  With it: CPU, free storage and freeable memory alarms, and an RDS event
  subscription for failover, failure, low storage and maintenance.

## Default parameters

| Parameter | Value | Why |
|---|---|---|
| `rds.force_ssl` | `1` | No unencrypted connections. |
| `ssl_min_protocol_version` | `TLSv1.2` | No TLS 1.0 or 1.1. |
| `password_encryption` | `scram-sha-256` | No MD5 password hashes. |
| `log_min_duration_statement` | `1000` | Log queries slower than a second. |
| `log_statement` | `ddl` | Log every schema change, and who made it. |
| `log_connections`, `log_disconnections` | `1` | Who connected, from where, for how long. |
| `log_lock_waits` | `1` | Log sessions waiting on a lock longer than `deadlock_timeout`. |
| `log_autovacuum_min_duration` | `10000` | Log autovacuum runs over ten seconds. |
| `idle_in_transaction_session_timeout` | `600000` | End sessions idle inside a transaction for ten minutes. |
| `shared_preload_libraries` | `pg_stat_statements` | Per-query statistics. Run `CREATE EXTENSION pg_stat_statements;` once. |
| `pg_stat_statements.track` | `top` | Track top-level statements. |

Override any of them, or add others, with `parameters`:

```hcl
parameters = {
  "idle_in_transaction_session_timeout" = { value = "60000" }
  "work_mem"                            = { value = "16384", apply_method = "immediate" }
}
```

<!-- BEGIN_TF_DOCS -->
## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| identifier | RDS instance identifier, unique in the account and region. Also names the security group, subnet group, parameter group, KMS alias and log groups. Put the environment in it, for example prod-app. | `string` | n/a | yes |
| subnet\_ids | Private subnets for the DB subnet group, in at least two Availability Zones. Multi-AZ puts the standby in a different zone from the primary, so two zones is the minimum, not a suggestion. | `list(string)` | n/a | yes |
| vpc\_id | VPC the database lives in. | `string` | n/a | yes |
| alarms | CloudWatch alarms (CPU, free storage, freeable memory) and an RDS event subscription (failover, failure, low storage, maintenance), all sent to sns\_topic\_arn. Null creates none. cpu\_percent is sustained for 15 minutes; free\_storage\_gib defaults to 10% of allocated\_storage, at least 2 GiB. The topic may be created in the same apply. | `object({ sns_topic_arn = string, cpu_percent = optional(number, 80), free_storage_gib = optional(number), freeable_memory_mib = optional(number, 256) })` | `null` | no |
| allocated\_storage | Initial storage in GiB. | `number` | `20` | no |
| allow\_major\_version\_upgrade | Allow a change of major version in engine\_version. Off so that a typo cannot start a one-way upgrade. See docs/operations.md before turning it on. | `bool` | `false` | no |
| allowed\_cidr\_blocks | CIDR ranges allowed to connect on the database port. Empty by default. Prefer allowed\_security\_group\_ids; use this for a VPN range or a peered VPC. | `list(string)` | `[]` | no |
| allowed\_security\_group\_ids | Security groups allowed to connect on the database port, typically your application's task or instance security group. This is the normal way in. | `list(string)` | `[]` | no |
| apply\_immediately | Apply instance changes now instead of in the maintenance window. Changing instance\_class with this set causes a failover in business hours. | `bool` | `false` | no |
| backup\_retention\_days | Days of automated backups and point-in-time recovery. 35 is the RDS maximum. 0 is refused: without it there is no point-in-time restore. Use the backup module for anything kept longer. | `number` | `14` | no |
| backup\_window | Daily UTC window for the automated snapshot, hh24:mi-hh24:mi. Must not overlap maintenance\_window. With Multi-AZ the snapshot is taken from the standby. | `string` | `"03:00-04:00"` | no |
| ca\_cert\_identifier | Certificate authority for the server certificate. Clients that verify the server (sslmode=verify-full) need this CA's bundle. | `string` | `"rds-ca-rsa2048-g1"` | no |
| create\_kms\_key | Create a customer managed KMS key for this database ($1 a month). You need one anyway to share snapshots with another account; the AWS managed aws/rds key cannot be shared. Set false and pass kms\_key\_arn to use your own. | `bool` | `true` | no |
| db\_name | Name of the database created at launch. Null creates none, leaving only the postgres database. | `string` | `"app"` | no |
| deletion\_protection | Refuse to delete the instance until this is set to false and applied. Keeps a stray terraform destroy from taking the database with it. | `bool` | `true` | no |
| engine\_version | PostgreSQL version. A major version alone ("17") lets RDS pick the current minor and auto\_minor\_version\_upgrade keep it current. The parameter group family is derived from the major version. | `string` | `"17"` | no |
| iam\_database\_authentication | Allow IAM database authentication alongside passwords. Costs nothing; lets you grant rds-db:connect to a role instead of handing out passwords. | `bool` | `true` | no |
| instance\_class | Instance class. Multi-AZ runs two of them, so the bill is twice the list price. Burstable classes (db.t4g.*) bill extra CPU credits when they run hot for long; see docs/cost.md. | `string` | `"db.t4g.medium"` | no |
| kms\_key\_arn | Your own customer managed KMS key for storage, snapshots, Performance Insights and the master password secret. Used only when create\_kms\_key is false, and required then. | `string` | `null` | no |
| kms\_key\_deletion\_window\_days | Waiting period before a created KMS key is deleted. Every snapshot encrypted with it becomes unreadable when it goes, so this is kept at the maximum. | `number` | `30` | no |
| log\_kms\_key\_arn | KMS key for the log groups. Its key policy must allow CloudWatch Logs. Null uses the CloudWatch Logs default encryption. | `string` | `null` | no |
| log\_retention\_days | Retention for the postgresql and upgrade CloudWatch log groups. The module creates them before the instance so RDS does not create them with no expiry. | `number` | `30` | no |
| maintenance\_window | Weekly UTC window for patches and pending changes, ddd:hh24:mi-ddd:hh24:mi. With Multi-AZ most patches apply to the standby first and then fail over, so expect one or two minutes of disconnects. | `string` | `"sun:04:30-sun:05:30"` | no |
| master\_username | Master user name. The password is generated by RDS and kept in Secrets Manager; it never appears in Terraform state. | `string` | `"dbadmin"` | no |
| max\_allocated\_storage | Upper limit in GiB for storage autoscaling. RDS grows the volume when free space drops below 10%. Storage never shrinks again. 0 turns autoscaling off. | `number` | `100` | no |
| monitoring\_interval | Enhanced Monitoring interval in seconds: 0 (off), 1, 5, 10, 15, 30 or 60. Off by default because it is billed as CloudWatch Logs ingestion. Gives per-process and OS metrics the free metrics do not have. | `number` | `0` | no |
| multi\_az | Keep a synchronous standby in a second Availability Zone with automatic failover. The point of this kit. Turning it off halves the instance cost and removes automatic failover; acceptable for a staging database, not for production. | `bool` | `true` | no |
| parameters | Extra or overriding parameter group settings, keyed by parameter name. They are merged over this module's defaults (TLS-only, slow query and DDL logging, idle transaction timeout). apply\_method is pending-reboot unless you say immediate, which only works for dynamic parameters. | `map(object({ value = string, apply_method = optional(string, "pending-reboot") }))` | `{}` | no |
| performance\_insights | Turn on Performance Insights with 7 days of history, which is free. Encrypted with the database KMS key. | `bool` | `true` | no |
| port | Port PostgreSQL listens on. | `number` | `5432` | no |
| skip\_final\_snapshot | Delete without a final snapshot. False takes one named <identifier>-final. The name is fixed: delete or rename an old final snapshot before destroying a database with the same identifier again. | `bool` | `false` | no |
| storage\_iops | Provisioned IOPS for gp3. Null uses the gp3 baseline (3000 IOPS; 12000 from 400 GiB). Only settable from 400 GiB. | `number` | `null` | no |
| storage\_throughput | Provisioned throughput in MiB/s for gp3. Null uses the baseline. Only settable from 400 GiB. | `number` | `null` | no |
| tags | Tags for every resource. Copied to snapshots. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| address | DNS name of the instance. It follows the primary through a failover; connect to this, never to an IP. |
| arn | RDS instance ARN. Pass it to the backup module's resource\_arns. |
| db\_name | Name of the database created at launch. |
| identifier | RDS instance identifier. |
| kms\_key\_arn | KMS key encrypting storage, snapshots, Performance Insights and the master secret. |
| log\_group\_names | CloudWatch log groups receiving the postgresql and upgrade logs. |
| master\_user\_secret\_arn | Secrets Manager secret holding the master user name and password, managed and rotated by RDS. Grant secretsmanager:GetSecretValue on it, plus kms:Decrypt on kms\_key\_arn, to whatever needs it. |
| master\_username | Master user name. For the application, create a separate role with only the privileges it needs. |
| parameter\_group\_name | Parameter group in use. |
| port | Port the database listens on. |
| resource\_id | RDS resource ID (db-...). Used in rds-db:connect IAM policies for IAM database authentication. |
| security\_group\_id | The database security group. Add ingress rules to it from outside the module if allowed\_security\_group\_ids does not fit. |
| subnet\_group\_name | DB subnet group. The restore drill script and a manual restore reuse it. |
<!-- END_TF_DOCS -->
