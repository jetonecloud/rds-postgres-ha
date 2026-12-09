SHELL := /bin/bash

TF_DIR := terraform

# Set TF=tofu to run everything with OpenTofu instead.
TF ?= terraform

.PHONY: help fmt fmt-check validate test lint scan docs check clean

help:
	@echo "Targets:"
	@echo "  fmt        - format terraform sources (writes)"
	@echo "  fmt-check  - check formatting without writing"
	@echo "  validate   - terraform validate every module and example"
	@echo "  test       - terraform test on modules and examples (mocked; no AWS credentials)"
	@echo "  lint       - tflint + yamllint + actionlint + shellcheck"
	@echo "  scan       - trivy config + secret scan, checkov"
	@echo "  docs       - regenerate module input/output tables (needs terraform-docs)"
	@echo "  check      - fmt-check + validate + test"
	@echo "  clean      - remove .terraform directories"
	@echo ""
	@echo "Variables: TF=$(TF)"

fmt:
	$(TF) fmt -recursive $(TF_DIR)

fmt-check:
	$(TF) fmt -check -recursive $(TF_DIR)

validate:
	@set -e; for d in $(TF_DIR)/modules/*/ $(TF_DIR)/examples/*/; do \
	  [ -f "$$d"versions.tf ] || continue; \
	  echo "== validate $$d"; \
	  $(TF) -chdir="$$d" init -backend=false -no-color >/dev/null; \
	  $(TF) -chdir="$$d" validate -no-color; \
	done

test:
	@set -e; for d in $(TF_DIR)/modules/*/ $(TF_DIR)/examples/*/; do \
	  if [ -d "$$d/tests" ]; then \
	    echo "== test $$d"; \
	    $(TF) -chdir="$$d" init -backend=false -no-color >/dev/null; \
	    $(TF) -chdir="$$d" test -no-color; \
	  fi; \
	done

lint:
	@command -v tflint >/dev/null 2>&1 \
	  && { tflint --init && tflint --recursive --config="$$(pwd)/.tflint.hcl"; } \
	  || echo "tflint not installed, skipping"
	@command -v yamllint >/dev/null 2>&1 && yamllint . || echo "yamllint not installed, skipping"
	@command -v actionlint >/dev/null 2>&1 \
	  && { [ -d .github/workflows ] && actionlint .github/workflows/*.yml || true; } \
	  || echo "actionlint not installed, skipping"
	@command -v shellcheck >/dev/null 2>&1 \
	  && { [ -d scripts ] && shellcheck scripts/*.sh || true; } \
	  || echo "shellcheck not installed, skipping"

scan:
	trivy config --severity HIGH,CRITICAL --exit-code 1 --ignorefile .trivyignore $(TF_DIR)/
	trivy filesystem --scanners secret --exit-code 1 .
	checkov --directory $(TF_DIR)/ --config-file .checkov.yml

docs:
	@for d in $(TF_DIR)/modules/*/; do terraform-docs -c .terraform-docs.yml "$$d"; done

check: fmt-check validate test

clean:
	find $(TF_DIR) -type d -name .terraform -prune -exec rm -rf {} +
	find $(TF_DIR) -name .terraform.lock.hcl -delete
