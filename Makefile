CHARTS := $(wildcard charts/*)

.PHONY: deps lint render test check

deps:
	@for c in $(CHARTS); do if grep -q '^dependencies:' $$c/Chart.yaml; then helm dependency build $$c >/dev/null || exit 1; fi; done

lint: deps
	@for c in $(CHARTS); do \
	  set -- $$c/ci/*-values.yaml; [ -f "$$1" ] || set -- ""; \
	  for v in "$$@"; do helm lint --strict --quiet $$c $${v:+-f $$v} || exit 1; done; \
	done

# Renders every application chart with each of its ci/*-values.yaml, the way Argo CD does.
render: deps
	@for c in $(CHARTS); do \
	  grep -q '^type: library' $$c/Chart.yaml && continue; \
	  set -- $$c/ci/*-values.yaml; [ -f "$$1" ] || set -- ""; \
	  for v in "$$@"; do helm template ci $$c $${v:+-f $$v} >/dev/null || exit 1; echo "rendered $$c $$v"; done; \
	done

test: deps
	@tests/license-package.sh
	@tests/global-env.sh
	@tests/postgres-tls.sh

check: lint render test
