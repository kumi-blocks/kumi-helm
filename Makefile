CHARTS := $(wildcard charts/*)
TESTED := $(patsubst %/tests,%,$(wildcard charts/*/tests))
DIST := .dist
REGISTRY ?= oci://ghcr.io/kumi-labs/charts

.PHONY: deps schema lint ct test check package login push

deps:
	@for c in $(CHARTS); do if grep -q '^dependencies:' $$c/Chart.yaml; then helm dependency build $$c >/dev/null || exit 1; fi; done

schema:
	python3 scripts/gen-schema.py

lint: deps
	python3 scripts/gen-schema.py --check
	@for c in $(CHARTS); do helm lint --strict $$c || exit 1; done

ct: deps
	ct lint --all --config ct.yaml

test: deps
	helm unittest --strict $(TESTED)

check: lint ct test

package: deps
	@mkdir -p $(DIST)
	@for c in $(CHARTS); do helm package $$c -d $(DIST) >/dev/null || exit 1; done
	@ls $(DIST)

login:
	@gh auth token | helm registry login ghcr.io -u $$(gh api user -q .login) --password-stdin

push: check package login
	@for p in $(DIST)/*.tgz; do helm push $$p $(REGISTRY) || exit 1; done
