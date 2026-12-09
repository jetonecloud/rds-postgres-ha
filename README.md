# rds-postgres-ha

Terraform modules for a production PostgreSQL database on Amazon RDS:
Multi-AZ, encrypted, TLS-only, with backups you have actually restored.
The parts everyone ends up writing, with the defaults you would arrive
at after the first incident.

- **A standby in a second Availability Zone.** Synchronous replication
  and automatic failover in one to two minutes. The endpoint follows the
  primary; nothing in the application changes.
- **Encrypted with a key you own.** A customer managed KMS key per
  database, with rotation, for storage, snapshots, Performance Insights
  and the password secret. Unlike the free `aws/rds` key, it can be
  shared, so backups can be copied to another account.
- **No password in Terraform state.** RDS generates the master password,
  keeps it in Secrets Manager and rotates it. IAM database
  authentication is on as well.
- **TLS 1.2 or nothing.** The parameter group refuses unencrypted
  connections, hashes passwords with SCRAM, and logs slow queries,
  schema changes, connections and lock waits.
- **Backups at three levels.** Point-in-time recovery for up to 35 days,
  AWS Backup snapshots kept daily for 35 days and monthly for a year,
  and an optional copy to another region or account behind a vault lock.
- **Hard to delete by accident.** Deletion protection, a final snapshot,
  automated backups that outlive the instance, and no major version
  upgrade until you ask for one.

It is one RDS for PostgreSQL instance with a standby. **It is not**
Aurora, not a Multi-AZ DB cluster with readable standbys, and it has no
read replicas, no RDS Proxy and no cross-region failover. It does not
create your VPC. See [`docs/limitations.md`](docs/limitations.md).

## Getting started

You need Terraform or OpenTofu 1.7+, a VPC with private subnets in two
Availability Zones, and the security group of whatever will connect.

```sh
git clone https://github.com/jetonecloud/rds-postgres-ha.git
cd rds-postgres-ha/terraform/examples/single-database

cp terraform.tfvars.example terraform.tfvars
$EDITOR terraform.tfvars
terraform init && terraform apply
```

The apply takes 15 to 25 minutes, most of it RDS creating the standby.
Then read the password from the secret in `master_user_secret_arn` and
connect from inside the VPC with `sslmode=verify-full`.
[`docs/operations.md`](docs/operations.md) has the commands, and how to
create a role for the application instead of using the master user.

Then run the restore drill once, so you know the backups work and how
long a restore takes:

```sh
scripts/restore-drill.sh --source staging-app
```

## Modules

| Module | What it does |
|---|---|
| [`postgres`](terraform/modules/postgres) | The instance, its KMS key, subnet group, security group, parameter group and log groups. Optional alarms, RDS event subscription and Enhanced Monitoring. |
| [`backup`](terraform/modules/backup) | AWS Backup vault and plan: daily and monthly snapshots, optional copies to another region or account, optional vault lock, job notifications. |

Each module's README lists its inputs and outputs, and the default
parameters with the reason for each.

Use them from your own Terraform by pinning a commit:

```hcl
module "postgres" {
  source = "github.com/jetonecloud/rds-postgres-ha//terraform/modules/postgres?ref=<commit-sha>"

  identifier                 = "prod-app"
  vpc_id                     = var.vpc_id
  subnet_ids                 = var.private_subnet_ids
  allowed_security_group_ids = [aws_security_group.app.id]

  alarms = { sns_topic_arn = aws_sns_topic.alerts.arn }
}

module "backup" {
  source = "github.com/jetonecloud/rds-postgres-ha//terraform/modules/backup?ref=<commit-sha>"

  name          = "prod-app-db"
  resource_arns = [module.postgres.arn]
}
```

## Examples

| Example | What it shows |
|---|---|
| [`single-database`](terraform/examples/single-database) | One database and its backup plan, module defaults otherwise. |
| [`production`](terraform/examples/production) | Alarms, RDS events and backup failures to an encrypted SNS topic, Enhanced Monitoring, a tuned parameter, 35 days of point-in-time recovery, and every backup copied to a second region behind a governance-mode vault lock. |
| [`scripts/restore-drill.sh`](scripts/restore-drill.sh) | Restores a point-in-time copy next to the source, prints how long it took, and deletes it. |

## Good to know

- **It costs about $100 a month** for the `single-database` example in
  us-east-1: about $95 for two `db.t4g.medium` instances (Multi-AZ
  doubles the instance price), plus storage, the KMS key and the
  secret. See [`docs/cost.md`](docs/cost.md).
- **A failover drops every connection.** It takes one to two minutes,
  and the application must reconnect and retry. Test it before you need
  it: `aws rds reboot-db-instance --force-failover`.
- **The standby does not serve reads.** It exists only to take over.
- **The password rotates every 7 days.** An application that reads it
  once at boot will fail to open new connections after a rotation. Read
  it again on an authentication error. See
  [`docs/operations.md`](docs/operations.md).
- **Changing a parameter usually needs a reboot.** Parameters default to
  `pending-reboot`; the change waits for the next reboot or failover.
- **The tests are mocked.** They check what Terraform would send to AWS,
  not that AWS accepts it. Apply to a non-production account first.

More in [`docs/limitations.md`](docs/limitations.md),
[`docs/design.md`](docs/design.md) and
[`docs/operations.md`](docs/operations.md).

## Development

No AWS credentials needed.

```sh
make check    # format, validate, test (add TF=tofu for OpenTofu)
make lint
make scan
```

## More

[CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md) ·
[CHANGELOG.md](CHANGELOG.md) · Apache-2.0, see [LICENSE](LICENSE).

Maintained by [Jet1](https://jetonecloud.com), a managed DevOps team.
[Book a 20-minute technical review](https://jetonecloud.com/book).
