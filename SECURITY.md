# Security Policy

## Supported versions

This project ships as Terraform source, not as a running service. Security
fixes land on `main` and are called out in [CHANGELOG.md](CHANGELOG.md).
Pull the fix and re-apply.

## Reporting a vulnerability

**Please do not open a public GitHub issue for a security vulnerability.**

Preferred: GitHub's private vulnerability reporting for this repository
(**Security** tab → **Report a vulnerability**).

Alternative: email **security@usejetone.com** with a description, its
impact, steps to reproduce (a minimal module call is ideal), and any
suggested fix.

We aim to acknowledge within 5 business days and to agree a disclosure
timeline with you before any public write-up.

## What counts as a security issue here

**In scope:**

- A security group rule that lets anything other than the listed
  security groups and CIDR ranges reach the database, with default
  settings.
- A setting that makes the instance publicly accessible, accepts
  unencrypted connections or TLS below 1.2, or stores data unencrypted.
- A password, or any secret value, ending up in Terraform state, outputs,
  logs or CI artefacts.
- An IAM role or KMS key policy that grants more than the module README
  and `docs/design.md` say.
- A path by which a recovery point in a locked vault can be deleted
  early.
- A CI change that lets a pull request reach AWS credentials.
- `scripts/restore-drill.sh` deleting or modifying anything other than
  the instance it created.

**Out of scope** (please use regular issues):

- Limitations documented in [docs/limitations.md](docs/limitations.md),
  including the default KMS key policy and `sslmode=require` clients not
  verifying the server.
- Settings you loosened from the defaults.
- Vulnerabilities in PostgreSQL or RDS themselves; report those to AWS.

## What you are responsible for

- Who can read the master secret (`secretsmanager:GetSecretValue` and
  `kms:Decrypt` on the key). Give applications their own roles.
- Who holds `kms:*`, `rds:*` and `backup:*` in IAM. The default key
  policy delegates to IAM.
- Database roles and grants. Terraform creates none.
- Terraform state holds the endpoint and secret ARN (not the password).
  Keep state in an encrypted, access-controlled backend anyway.

## Our own security posture

- **No AWS credentials in CI.** `validate.yml` has `contents: read` and no
  `id-token`; every test runs against mocked providers.
- **GitHub Actions are pinned by commit SHA**, with the version in a
  trailing comment.
- **Trivy is pinned and checksum-verified** before it runs; Checkov is
  pinned by version.
- **The AWS provider is pinned** with an upper bound.
