# Makefile — the verify entry of the repository. AGENTS.md records `make verify` only:
# new checks go into these targets, never into a second command.
SHELLS := scripts/crypto_research_ctl.sh tests/run.sh tests/run_acceptance.sh tests/lib.sh tests/doc_links.sh \
          $(wildcard scripts/*/*.sh) $(wildcard tests/cases/*.sh) $(wildcard tests/acceptance/*.sh)
PERLS := $(wildcard scripts/*.pl scripts/*/*.pl scripts/*/*.pm)

# `verify` reaches `test` through a sub-make on purpose: the recipe line is what the delivery pipeline reads to
# prove the test entry is part of the Full Verify (a bare prerequisite list has no recipe to read), and that reader
# takes the first word of a recipe line as the tool, so these two lines must not start with `@`.
.PHONY: verify lint test
verify:
	$(MAKE) --no-print-directory lint
	$(MAKE) --no-print-directory test

lint:
	@for f in $(SHELLS); do bash -n "$$f" || exit 1; /bin/bash -n "$$f" || exit 1; done
	@for f in $(PERLS); do perl -Iscripts/ledger -Iscripts/fetch -Iscripts/market -c "$$f" >/dev/null || exit 1; done
	@if command -v shellcheck >/dev/null 2>&1; then shellcheck --shell=bash -S warning $(SHELLS); else echo "lint: shellcheck not installed, skipped"; fi
	@bash tests/doc_links.sh # every relative link in SKILL.md and references/ resolves (docs/design/ too when it is present)

test:
	bash tests/run.sh
	bash tests/run_acceptance.sh
