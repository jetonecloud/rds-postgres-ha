# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project follows [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.1.0] - 2026-12-09

Initial release.

### Added

- `postgres` module: a Multi-AZ RDS for PostgreSQL instance on gp3 with
  storage autoscaling; a customer managed KMS key with rotation for
  storage, snapshots, Performance Insights and the master secret; the
  master password generated and rotated by RDS in Secrets Manager; IAM
  database authentication; a parameter group per major version that
  enforces TLS 1.2+, SCRAM passwords and logs slow queries, DDL,
  connections, lock waits and long autovacuums; a private security
  group with ingress only from listed security groups and ranges; log
  groups with retention created before the instance; deletion
  protection, a final snapshot and automated backups that outlive the
  instance; optional CPU, storage and memory alarms, an RDS event
  subscription and Enhanced Monitoring.
- `backup` module: an AWS Backup vault and plan with daily (35 days) and
  monthly (one year) rules, optional copies to another region or
  account, an optional governance or compliance vault lock, and job
  notifications.
- `single-database` and `production` examples, the latter with an
  encrypted alerts topic and copies to a second region.
- `scripts/restore-drill.sh`: restores a point-in-time copy, reports the
  restore time and deletes it.
- `terraform test` suites for both modules and both examples, against
  mocked providers.
- CI: fmt, validate and test on Terraform and OpenTofu, tflint, yamllint,
  actionlint, shellcheck, Trivy and Checkov.
