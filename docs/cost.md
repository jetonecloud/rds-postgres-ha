# Cost

Approximate on-demand list prices in us-east-1 at the time of writing.
Check the [RDS pricing page](https://aws.amazon.com/rds/postgresql/pricing/)
for your region; the shape of the bill matters more than the cents.

## The single-database example at rest

| Item | Monthly |
|---|---|
| 2 × `db.t4g.medium` (primary and standby) | ~$95 |
| 20 GiB gp3, Multi-AZ (billed twice) | ~$5 |
| KMS key | $1 |
| Secrets Manager secret for the master password | $0.40 |
| Automated backups up to the size of the database | $0 |
| Performance Insights, 7 days | $0 |
| **Total** | **~$100** |

The `production` example on `db.m7g.large` with 100 GiB is about $250
for the instances, $23 for storage, plus the items below.

## What changes the bill

- **Multi-AZ doubles the instance and storage price.** That is the price
  of automatic failover. `multi_az = false` halves it, and is reasonable
  for staging.
- **Burstable classes bill CPU credits.** RDS runs `db.t4g` in unlimited
  mode: sustained CPU above the baseline (20% for `db.t4g.medium`) is
  billed per vCPU-hour on top. A database that is busy all day belongs on
  `db.m7g` or similar.
- **Storage grows and never shrinks.** Autoscaling raises
  `allocated_storage` up to `max_allocated_storage` (100 GiB by default)
  and you pay for the new size from then on.
- **Backup storage beyond the free allowance.** Automated backups are
  free up to the total size of your databases in the region. AWS Backup
  snapshots are billed as snapshot storage, incremental after the
  first. A year of monthly snapshots of a 20 GiB database is a few
  dollars a month; of a 1 TiB database it is not.
- **Cross-region copies** pay data transfer for every copy and snapshot
  storage in the second region.
- **A vault lock in compliance mode** commits you to paying for every
  locked recovery point until it expires.
- **Enhanced Monitoring** (`monitoring_interval`) is billed as CloudWatch
  Logs ingestion. A few dollars a month at 60 seconds, much more at 1.
- **Logs** are CloudWatch Logs ingestion and storage. With the default
  parameters the volume is small; `log_statement = all` is not.
- **Alarms** are $0.10 each a month. The module creates three.

## What it does not cost

No NAT gateway, no RDS Proxy, no load balancer, no Lambda. The RDS event
subscription and IAM database authentication are free.
