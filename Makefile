CHARTS := $(wildcard charts/*)

.PHONY: deps lint render check

deps:
	@for c in $(CHARTS); do if grep -q '^dependencies:' $$c/Chart.yaml; then helm dependency build $$c >/dev/null || exit 1; fi; done

lint: deps
	@for c in $(CHARTS); do \
	  v=; [ -f $$c/ci/ci-values.yaml ] && v="-f $$c/ci/ci-values.yaml"; \
	  helm lint --strict --quiet $$c $$v || exit 1; \
	done

# Renders every application chart with its ci/ci-values.yaml, the way Argo CD does.
render: deps
	@for c in $(CHARTS); do \
	  grep -q '^type: library' $$c/Chart.yaml && continue; \
	  v=; [ -f $$c/ci/ci-values.yaml ] && v="-f $$c/ci/ci-values.yaml"; \
	  helm template ci $$c $$v >/dev/null || exit 1; echo "rendered $$c"; \
	done

check: lint render
