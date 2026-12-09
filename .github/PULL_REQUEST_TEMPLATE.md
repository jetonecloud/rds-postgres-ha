## What this changes

<!-- One or two sentences. The "why" matters more than the "what". -->

## Why

<!-- For an RDS, KMS, parameter or AWS Backup behaviour, link the AWS
documentation page. -->

## Checklist

- [ ] Nothing loosened by default (Multi-AZ stays on, the database stays
      private and TLS-only, the password stays out of state, deletion
      protection and the final snapshot stay on)
- [ ] Nothing that can lose data without a second, deliberate step
- [ ] No new fixed monthly cost on by default; if there is one, it is
      stated in the variable description and `docs/cost.md`
- [ ] A parameter change says whether it needs a reboot
- [ ] Any new `Resource: "*"` has a comment saying why
- [ ] Any new `.trivyignore` entry or Checkov skip carries its reason
- [ ] Docs updated in this PR (module README, `docs/` if a decision changed)
- [ ] A `terraform test` assertion covers it

## What I tested

- [ ] `make check`
- [ ] `make check TF=tofu`
- [ ] `make lint` / `make scan`
- [ ] Applied in a real account — which modules:
