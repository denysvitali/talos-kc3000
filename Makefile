WORK ?= $(CURDIR)/_out
.PHONY: test kernel talos check-upstream
test:
	@for file in scripts/* tests/*.sh; do bash -n "$$file" || exit 1; done
	tests/run.sh
	tests/cache.sh
	tests/signing.sh
kernel talos: test
	scripts/build.sh "$(WORK)" $@
check-upstream:
	scripts/check-upstream.sh
