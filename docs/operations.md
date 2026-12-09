# Operations

Day-two tasks, with the commands. Replace `prod-app` with your
identifier. Every command runs with the AWS CLI v2.

## Connecting

The database is private. Connect from something inside the VPC: an
application task, an SSM session on an instance, or a VPN.

Read the master credentials from the secret:

```sh
SECRET_ARN=$(terraform output -raw master_user_secret_arn)
aws secretsmanager get-secret-value --secret-id "$SECRET_ARN" \
  --query SecretString --output text   # {"username":"dbadmin","password":"..."}
```

Connect with the server certificate verified. `sslmode=require` encrypts
but accepts any certificate; `verify-full` also checks it is the RDS
server you meant:

```sh
curl -fsSO https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem
psql "host=$(terraform output -raw address) port=5432 dbname=app user=dbadmin \
      sslmode=verify-full sslrootcert=global-bundle.pem"
```

### Give the application its own role

The master user owns everything. The application should not:

```sql
CREATE ROLE app_rw LOGIN PASSWORD '...';        -- or see IAM authentication below
GRANT CONNECT ON DATABASE app TO app_rw;
GRANT USAGE, CREATE ON SCHEMA public TO app_rw;  -- drop CREATE if migrations run as another role
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO app_rw;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT USAGE, SELECT ON SEQUENCES TO app_rw;
CREATE EXTENSION IF NOT EXISTS pg_stat_statements;
```

Store that password in a secret of your own. RDS rotates only the master
password.

### The master password rotates

RDS rotates the master password every 7 days. Existing connections stay
open; new ones need the new password. Anything that uses the master
user (a migration job, an admin tool) must fetch the secret when it
starts, and fetch it again when authentication fails, rather than
caching it for the life of a process.

### IAM database authentication

Grant a role `rds-db:connect` on the database user, then connect with a
token instead of a password:

```sql
CREATE ROLE app_iam LOGIN;
GRANT rds_iam TO app_iam;
```

```json
{
  "Effect": "Allow",
  "Action": "rds-db:connect",
  "Resource": "arn:aws:rds-db:us-east-1:111111111111:dbuser:<resource_id output>/app_iam"
}
```

```sh
TOKEN=$(aws rds generate-db-auth-token --hostname "$HOST" --port 5432 --username app_iam)
PGPASSWORD="$TOKEN" psql "host=$HOST dbname=app user=app_iam sslmode=verify-full sslrootcert=global-bundle.pem"
```

Tokens last 15 minutes and new IAM connections are rate limited, so this
suits jobs and humans better than a busy connection pool.

## Testing a failover

Do this before you need it, against staging and then production in a
quiet hour:

```sh
aws rds reboot-db-instance --db-instance-identifier prod-app --force-failover
```

Watch the application. Expect one to two minutes of failed connections,
then recovery without a deploy. If it does not recover, the usual causes
are a connection pool that never re-resolves DNS (the JVM caches DNS
forever by default; set `networkaddress.cache.ttl=5`) or that holds dead
connections without a validation query.

## Restoring

Every restore creates a **new** instance. RDS cannot restore over an
existing one.

### Point in time (the common case)

Someone ran a bad migration at 14:02:

```sh
aws rds restore-db-instance-to-point-in-time \
  --source-db-instance-identifier prod-app \
  --target-db-instance-identifier prod-app-restore \
  --restore-time 2026-12-09T14:01:00Z \
  --db-subnet-group-name prod-app \
  --vpc-security-group-ids <security_group_id output> \
  --db-parameter-group-name <parameter_group_name output> \
  --no-publicly-accessible --manage-master-user-password
```

Then either copy the lost rows back into production with `pg_dump` /
`psql`, which keeps Terraform's view of the world intact, or, for a
total loss, cut over to the restored instance:

1. Stop writes to `prod-app`.
2. Rename `prod-app` to `prod-app-old`, then `prod-app-restore` to
   `prod-app` (`aws rds modify-db-instance --new-db-instance-identifier
   ... --apply-immediately`). The endpoint name follows the identifier,
   so the application needs no change.
3. `terraform plan` will now show drift, such as Single-AZ and settings
   the restore did not carry. Apply to bring the restored instance back
   in line, and `terraform state rm` / `import` if anything needs
   re-attaching.

### From an AWS Backup recovery point

For anything older than the point-in-time window, or in the DR region:

```sh
aws backup list-recovery-points-by-backup-vault --backup-vault-name prod-app-db \
  --query 'RecoveryPoints[].[CreationDate,RecoveryPointArn]' --output text
```

Restore from the console (AWS Backup → Vaults → recovery point →
Restore), or with `aws backup start-restore-job` using the module's
`role_arn` output.

### The restore drill

```sh
scripts/restore-drill.sh --source prod-app
```

Restores the latest restorable time next to the source, Single-AZ, with
the same network and parameters, reports how many minutes it took, and
deletes it. `--keep` leaves it running so you can inspect the data;
`--time` picks a point; `--dry-run` prints the restore call. Run it
monthly. The number it prints is your restore time; it grows with the
database.

## Changing the instance class

Change `instance_class` and apply. With `apply_immediately = false` (the
default) it happens in the maintenance window. With Multi-AZ, RDS
resizes the standby, fails over to it, then resizes the old primary:
expect one failover's worth of disconnects.

## Major version upgrades

A major upgrade (16 to 17) takes the database down on both instances at
once; Multi-AZ does not help. Expect 10 to 30 minutes for a small
database.

1. Restore a copy with `scripts/restore-drill.sh --keep` and upgrade
   that first. Run your test suite against it.
2. Check extensions: `SELECT * FROM pg_extension;` and the
   [supported extension versions](https://docs.aws.amazon.com/AmazonRDS/latest/PostgreSQLReleaseNotes/postgresql-extensions.html)
   for the target version.
3. In Terraform: `engine_version = "17"`,
   `allow_major_version_upgrade = true`, `apply_immediately = true`, in a
   maintenance window you announced.
4. Apply. The parameter group of the new family is created first.
5. Afterwards run `ANALYZE;` in every database; the planner statistics
   are not carried over. Then set `allow_major_version_upgrade` back to
   false.

## Copying backups to another account

A copy in a separate account is the one an attacker with admin rights in
production cannot delete. Setup outside this module:

1. Turn on cross-account backup in AWS Organizations (AWS Backup →
   Settings, from the management account).
2. In the backup account, create a vault with a customer managed key and
   an access policy allowing `backup:CopyIntoBackupVault` from the
   production account.
3. In production, add the backup account to the database KMS key's
   policy (`kms:Decrypt`, `kms:DescribeKey`, `kms:CreateGrant`). This is
   why the module creates a customer managed key: `aws/rds` cannot be
   shared.
4. Pass `copy = { vault_arn = "<vault in the backup account>" }` to the
   `backup` module.
5. Lock that vault, in the backup account.

## Rotating the CA certificate

When AWS announces a CA expiry, set `ca_cert_identifier` to the new CA.
Clients using `verify-full` with the global bundle need no change. The
change restarts the database; schedule it.
