---
name: Bug report
about: Something does not work as documented
title: ""
labels: bug
assignees: ""
---

## What happened

<!-- Include the actual error. If an AWS API call failed, the full error
message and the operation name. For an instance stuck in a status, the
status and the latest RDS events. Redact account IDs and endpoints. -->

## What you expected

## Which part

- [ ] `postgres` module (instance, parameters, KMS, security group, alarms)
- [ ] `backup` module (vault, plan, copies, lock, notifications)
- [ ] An example — which one:
- [ ] `scripts/restore-drill.sh`
- [ ] Documentation
- [ ] CI

## Reproduction

<!-- A minimal tfvars diff or module call is ideal. -->

## Environment

- Terraform or OpenTofu version:
- AWS provider version:
- Region:
- PostgreSQL version and instance class:

## Checked already

- [ ] This is not one of the documented limitations in
      [`docs/limitations.md`](../../docs/limitations.md)
