WORK ?= $(CURDIR)/_out
.PHONY: test kernel talos check-upstream
test:
	@for file in scripts/*.sh scripts/version tests/*.sh; do bash -n "$$file" || exit 1; done
	python3 scripts/verify-k2.py --profile
	python3 tests/k2.py
	tests/run.sh
	tests/cache.sh
	tests/signing.sh
kernel talos: test
	scripts/build.sh "$(WORK)" $@
check-upstream:
	scripts/check-upstream.sh
