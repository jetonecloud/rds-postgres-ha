# Design

Why the modules look the way they do. Each section is a decision and
what it costs you.

## Multi-AZ instance, not a cluster, not Aurora

RDS offers three ways to survive an Availability Zone failure:

| | Multi-AZ instance (this kit) | Multi-AZ DB cluster | Aurora PostgreSQL |
|---|---|---|---|
| Standbys | 1, not readable | 2, readable | Up to 15 readers |
| Failover | 1-2 minutes | Under 35 seconds | About 30 seconds |
| Instance classes | All, including `db.t4g` | m5d/m6gd/r5d/r6gd and newer, no burstable | Aurora classes |
| Storage | gp3, pay for what you allocate | io1/io2/gp3, three copies | Billed per GB used and per I/O (or I/O-Optimized) |
| Cheapest production setup | ~$95/month | Several hundred a month | Depends on I/O; hard to predict |

For a startup the Multi-AZ instance is the right first database: it is
the cheapest way to get automatic failover, works on small burstable
classes, behaves exactly like PostgreSQL, and moves to the other two
later by snapshot and restore. Its weaknesses, a longer failover and an
idle standby, are listed in [limitations.md](limitations.md).

## A customer managed key per database

The `aws/rds` key is free and needs no thought, which is why most
databases end up on it. Two things it cannot do:

1. **Be shared with another account.** Snapshots encrypted with it can
   never be copied to a backup account, which is the only place a backup
   is safe from someone with admin rights in production.
2. **Be changed later.** Encryption is chosen when the instance is
   created. Moving to another key means snapshot, copy with the new key,
   restore, and cut over.

So the module creates one key per database ($1 a month), with rotation
and the longest deletion window. The key policy is the AWS default: the
account owns the key and IAM policies decide who may use it. RDS,
Secrets Manager and Performance Insights use it through grants on the
caller's behalf and need no statement of their own.

Pass `create_kms_key = false` and `kms_key_arn` to use a key you manage
centrally.

## The password never passes through Terraform

`manage_master_user_password = true`: RDS generates the password, stores
it in a Secrets Manager secret encrypted with the database key, and
rotates it every 7 days. Terraform state holds the secret's ARN, never
the value. The alternative, a `random_password` passed to the instance,
puts the password in state in plain text, and state is copied around far
more than anyone intends.

The cost is that applications must read the secret, and read it again
after a rotation. See [operations.md](operations.md#connecting).

IAM database authentication is turned on too. It is free and lets a role
connect with `rds-db:connect` and a 15-minute token instead of a
password. It is not used for anything until you grant it.

## Parameters

The defaults and the reason for each are in the
[`postgres` module README](../terraform/modules/postgres/README.md#default-parameters).
Three choices worth explaining:

- **Everything is `pending-reboot`.** `immediate` is refused by RDS for
  static parameters, and which ones are static depends on the version.
  `pending-reboot` is accepted for both, and on a new instance every
  parameter is in force from the start anyway. Pass `immediate` for a
  dynamic parameter you want applied now.
- **`log_statement = ddl`, not `all` or `mod`.** Schema changes are rare
  and important; every write is neither, and logging it costs CloudWatch
  ingestion and leaks data into logs.
- **The parameter group is named by prefix and replaced before it is
  destroyed.** A major version upgrade needs a group of the new family,
  and RDS will not delete the old group while the instance uses it. With
  `name_prefix` and `create_before_destroy`, `engine_version = "18"`
  creates the new group, moves the instance, then deletes the old one.

## Three levels of backup

| | Restores to | Kept for | Survives |
|---|---|---|---|
| RDS automated backups (`postgres`) | Any second in the window | 1-35 days | The instance being deleted, until retention runs out |
| AWS Backup snapshots (`backup`) | The time of the snapshot | As long as you set: 35 days daily, a year monthly by default | The instance being deleted; with a vault lock, a person trying to delete them |
| AWS Backup copies (`backup`, `copy`) | The time of the snapshot | Separately set | A region outage; in another account, a compromised production account |

Point-in-time recovery stays with RDS (`enable_continuous_backup =
false` in the backup plan). AWS Backup can take it over, but then the
retention you set on the instance no longer means what it says, and
there are two places to look when you need a restore.

## Network

The security group has ingress on the database port from the security
groups and CIDR ranges you list, and nothing else. It has no egress
rules: an RDS instance opens no connections of its own that a security
group governs. `0.0.0.0/0` is refused by validation, and the instance is
never publicly accessible; there is no variable to change that.

## Logs

RDS creates its CloudWatch log groups on first write, with no expiry.
The module creates `/aws/rds/instance/<identifier>/postgresql` and
`.../upgrade` first, with a retention period, and the instance depends
on them.

## Optional features are objects

`alarms`, `copy`, `notifications` and `vault_lock` are objects that
default to null, instead of a string ARN that defaults to null. This is
not style. When the SNS topic or the destination vault is created in the
same apply, its ARN is unknown at plan time, and Terraform cannot decide
a `count` on whether an unknown string is null. Whether an object was
passed is always known. The `production` example test exists to catch a
regression here. `create_kms_key` is a bool for the same reason.

## What the tests prove

Each module and example has a `terraform test` suite against
`mock_provider`. They assert the claims in the README: Multi-AZ,
private, encrypted with the module's key, no password argument, TLS-only
parameters, deletion protection and a final snapshot, nothing billed
extra by default, backups retained and copied, validation refusing
`0.0.0.0/0` and a zero backup retention, and the examples planning with
everything created in the same apply.

They do not prove that AWS accepts the configuration. Only an apply
does.
