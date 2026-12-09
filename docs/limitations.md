# Limitations

What this kit does not do, and what to do instead.

## Scope

1. **One instance with one standby.** No read replicas, no RDS Proxy, no
   Aurora, no Multi-AZ DB cluster. *Workaround:* add an
   `aws_db_instance` with `replicate_source_db = module.postgres.identifier`
   for read replicas; the design notes explain when to move to a cluster
   or Aurora.

2. **No VPC, subnets or application security group.** You bring them.

3. **No database users, schemas or grants.** Terraform creates the
   instance and the master user. Create application roles with SQL; see
   [operations.md](operations.md#give-the-application-its-own-role).

4. **PostgreSQL only.** No MySQL or MariaDB variant.

## Availability

5. **The standby is not readable.** It costs as much as the primary and
   does nothing but wait. That is the trade for the cheapest automatic
   failover RDS has.

6. **A failover takes one to two minutes and drops every connection.**
   The application must reconnect and retry. Connection pools that cache
   DNS forever, or never validate connections, stay broken after a
   failover. Test with `--force-failover`.

7. **Some changes still cause downtime.** A major version upgrade stops
   both instances together. Changing the instance class or applying
   most patches costs a failover. A change of encryption key, or from
   unencrypted, means a new instance.

8. **One region.** The DR copies are backups, not a standby. Recovering
   in another region means a restore there, and your restore time is
   whatever the restore drill measures.

## Backups

9. **Restores create a new instance.** Terraform does not restore into
   the existing one, and after a cut-over the new instance needs bringing
   back under Terraform. See [operations.md](operations.md#restoring).

10. **Point-in-time recovery is capped at 35 days.** That is the RDS
    maximum. Older restores come from AWS Backup snapshots, to the time
    the snapshot was taken, not to the second.

11. **Copies to another account need setup outside this module:** an
    Organizations setting, a vault and policy in the other account, and
    a key policy change. Listed in [operations.md](operations.md#copying-backups-to-another-account).

12. **The final snapshot name is fixed** (`<identifier>-final`). Destroy
    a database, recreate it with the same identifier and destroy it again,
    and the second destroy fails until you delete or rename the first
    final snapshot. Deliberately: a timestamped name would make every plan
    show a change.

13. **A compliance-mode vault lock cannot be undone**, by you, the root
    user or AWS Support. The examples use governance mode.

## Security

14. **TLS is enforced, verification is not.** The server refuses
    unencrypted connections, but `sslmode=require` on the client accepts
    any certificate. Use `verify-full` with the RDS CA bundle.

15. **The master password rotates every 7 days.** A process that reads it
    once and caches it will fail to connect after a rotation. Applications
    should use their own role. See
    [operations.md](operations.md#the-master-password-rotates).

16. **The KMS key policy is the AWS default:** the account owns the key and
    IAM decides who uses it. Anyone with `kms:*` in IAM can use or
    schedule deletion of the key. If you need a key policy that names its
    administrators and users, pass your own key.

17. **Logs are not encrypted with a customer managed key by default.**
    Pass `log_kms_key_arn` with a key whose policy allows CloudWatch Logs.

## Parameters and observability

18. **Parameter changes wait for a reboot.** They default to
    `pending-reboot`. Pass `apply_method = "immediate"` for dynamic
    parameters, or reboot (which, with Multi-AZ, can be a failover:
    `--force-failover`).

19. **Enhanced Monitoring is off.** Free metrics and Performance Insights
    (7 days, free) cover most cases. `monitoring_interval = 60` for
    per-process metrics. Longer Performance Insights retention, now
    sold as the Database Insights advanced mode, is billed per vCPU and
    not set here.

20. **Three alarms, chosen to be quiet.** CPU, free storage and freeable
    memory. No alarm on connections, replication slots, transaction ID
    wraparound or query latency; those depend on your workload.
    *Workaround:* add `aws_cloudwatch_metric_alarm` resources on the
    `identifier` output.

## Testing

21. **The tests are mocked.** They check what Terraform would send to AWS,
    not that AWS accepts it. Apply to a non-production account first, and
    run the restore drill there.
