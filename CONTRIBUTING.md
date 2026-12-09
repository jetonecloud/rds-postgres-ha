# Contributing

Thanks for considering a contribution. People keep their only copy of
their company's data in databases built from these modules. Please weigh
changes accordingly.

## Ground rules

- **Never loosen a default.** Multi-AZ stays on, the database stays
  private and TLS-only, the password stays out of Terraform state,
  deletion protection and the final snapshot stay on, major upgrades
  stay opt-in. A looser setting goes behind a variable whose description
  says what you give up. `terraform test` asserts the defaults.

- **Nothing that can lose data in one step.** Deleting, replacing or
  re-encrypting the instance, or deleting a recovery point, must need a
  deliberate second change.

- **Never add a fixed monthly cost by default.** State any cost in the
  variable description and in `docs/cost.md`.

- **Say whether a parameter change needs a reboot.** And for which
  PostgreSQL versions it exists.

- **Check AWS documentation, don't rely on memory.** Which parameters
  are static, what a Multi-AZ failover does during a change, what AWS
  Backup can do for RDS: link the AWS page in the PR.

- **Be honest about limits.** If RDS cannot do something, say so in the
  module README and `docs/limitations.md`, with the workaround.

- **Explain every wildcard and every skip.** A `Resource: "*"` needs a
  comment saying why. So does every `.trivyignore` entry and every
  Checkov skip.

- **Keep modules standalone.** Plain Terraform, the AWS provider only,
  no Lambda, copyable into another repo.

## Development

Nothing below needs AWS credentials.

```sh
make fmt              # format
make check            # fmt-check, validate, terraform test (modules and examples)
make check TF=tofu    # the same with OpenTofu
make lint             # tflint, yamllint, actionlint, shellcheck
make scan             # trivy, checkov
make docs             # regenerate module input/output tables (terraform-docs)
```

Every module and example has a `tests/` directory with `terraform test`
files against `mock_provider`. Add an assertion for anything you add.

The mocked tests cannot tell you whether AWS accepts a change. If you
touched the instance, the parameter group, KMS or the backup plan, apply
an example to a real account, run `scripts/restore-drill.sh` against it,
and say so in the PR.

## Pull requests

1. **One concern per PR.** The module split is a good guide.
2. **Update the docs in the same PR**: the module README (`make docs`),
   and `docs/` if a decision or limit changed.
3. **Add or update a test.**
4. **Say what you tested against**: `make check`, and whether you applied
   it to a real account.
5. **CI must pass.** `validate.yml` needs no AWS credentials and never
   will.

### Commit messages

[Conventional Commits](https://www.conventionalcommits.org/):
`feat:`, `fix:`, `docs:`, `test:`, `ci:`, `chore:`. Say what changed and
why. The why matters more here.

## Good first contributions

- **A read replica option**, in the same region, with its own alarm on
  `ReplicaLag`.
- **More alarms behind a flag**: `DatabaseConnections` against
  `max_connections`, `MaximumUsedTransactionIDs` for wraparound.
- **A cross-account backup example**, with the vault, key and policies
  in the backup account.
- **An RDS Proxy module** for applications with many short connections.
- **The restore drill as a scheduled GitHub Actions workflow** using
  OIDC, for teams that want it to run monthly without a human.

## Reporting bugs vs. security issues

Regular bugs: open a GitHub issue.

Security issues, such as a default that lets something other than the
listed sources connect, a plaintext connection being accepted, or a
password ending up in state: see [SECURITY.md](SECURITY.md). Please do
not open a public issue.
