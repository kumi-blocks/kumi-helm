# The dev environment on the k3s cluster: every release in order, with helm upgrade --install.
# Infra goes first as releases of its own, then the Kumi blocks. See README.md.
KUBECONFIG ?= $(HOME)/.kube/kumi-dev.yaml
export KUBECONFIG

AUTH ?= dev-issuer
# KURA_DIRECT=1 also publishes the Kura APIs on the node (8120, 8121), bypassing Envoy. Off by default (ADR-0014).
KURA_DIRECT ?=
TIMEOUT ?= 10m

-include images.mk

NS_OPERATORS := cnpg-system
NS_INFRA := kumi-infra
NS_OBS := kumi-observability
NS_APPS := kumi

CNPG_VERSION := 0.30.0
REDPANDA_VERSION := 26.3.2
VALKEY_VERSION := 1.1.1
VAULT_VERSION := 0.35.0
OTEL_VERSION := 0.184.3
PROMETHEUS_VERSION := 31.2.0
TEMPO_VERSION := 3.2.2
LOKI_VERSION := 22.1.0
GRAFANA_VERSION := 15.0.0

CHARTS := ../../charts
SECRETS := .secrets
NODE_IP = $(firstword $(shell kubectl --kubeconfig $(KUBECONFIG) get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}'))
HELM := helm upgrade --install --wait --timeout $(TIMEOUT)
KAGI_OVERLAY = $(if $(filter kagi,$(AUTH)),-f values/auth-kagi/$(1).yaml)

.PHONY: up infra observability apps repos namespaces pull-secret edge-cert \
	cnpg postgres redpanda valkey vault otel-collector prometheus tempo loki grafana \
	dev-issuer platform-hashira platform-kagi core-kura edge-torii kura-external status ports down

up: infra observability apps

infra: repos namespaces pull-secret cnpg postgres redpanda valkey vault

observability: repos namespaces prometheus tempo loki otel-collector grafana

apps: namespaces pull-secret edge-cert dev-issuer platform-hashira platform-kagi core-kura edge-torii

repos:
	@helm repo add cnpg https://cloudnative-pg.github.io/charts --force-update >/dev/null
	@helm repo add redpanda https://charts.redpanda.com --force-update >/dev/null
	@helm repo add valkey https://valkey.io/valkey-helm/ --force-update >/dev/null
	@helm repo add hashicorp https://helm.releases.hashicorp.com --force-update >/dev/null
	@helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts --force-update >/dev/null
	@helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update >/dev/null
	@helm repo add grafana-community https://grafana-community.github.io/helm-charts --force-update >/dev/null
	@helm repo update >/dev/null

namespaces:
	@for ns in $(NS_OPERATORS) $(NS_INFRA) $(NS_OBS) $(NS_APPS); do \
		kubectl create namespace $$ns --dry-run=client -o yaml | kubectl apply -f - >/dev/null; done

# The pull secret for ghcr.io/kumi-labs, from GHCR_TOKEN or the gh CLI token. Never written to disk.
pull-secret:
	@GHCR_USER=$${GHCR_USER:-$$(gh api user -q .login)}; \
	GHCR_TOKEN=$${GHCR_TOKEN:-$$(gh auth token)}; \
	auth=$$(printf '%s:%s' "$$GHCR_USER" "$$GHCR_TOKEN" | base64 | tr -d '\n'); \
	for ns in $(NS_INFRA) $(NS_APPS); do \
		printf '{"auths":{"ghcr.io":{"auth":"%s"}}}' "$$auth" \
		| kubectl create secret generic ghcr-pull -n $$ns --type=kubernetes.io/dockerconfigjson \
			--from-file=.dockerconfigjson=/dev/stdin --dry-run=client -o yaml | kubectl apply -f - >/dev/null; done

# Self-signed certificate for Envoy, for the node address and localhost. The key stays in .secrets (gitignored).
edge-cert:
	@mkdir -p $(SECRETS)
	@test -f $(SECRETS)/tls.crt || { openssl ecparam -name prime256v1 -genkey -noout -out $(SECRETS)/tls.key && \
		openssl req -x509 -new -key $(SECRETS)/tls.key -days 365 -subj "/CN=kumi-dev" -out $(SECRETS)/tls.crt \
		-addext "subjectAltName=DNS:localhost,DNS:edge-envoy,IP:127.0.0.1,IP:$(NODE_IP)$(if $(DEV_DNS),$(comma)DNS:$(DEV_DNS))"; }
	@kubectl create secret tls edge-envoy-tls -n $(NS_APPS) --cert=$(SECRETS)/tls.crt --key=$(SECRETS)/tls.key \
		--dry-run=client -o yaml | kubectl apply -f - >/dev/null

comma := ,

cnpg:
	$(HELM) cnpg cnpg/cloudnative-pg --version $(CNPG_VERSION) -n $(NS_OPERATORS) -f values/cloudnative-pg.yaml

postgres:
	$(HELM) kumi-postgres $(CHARTS)/kumi-postgres -n $(NS_INFRA) -f values/kumi-postgres.yaml
	kubectl wait --for=condition=Ready cluster/kumi-pg -n $(NS_INFRA) --timeout=$(TIMEOUT)
	@for db in kumi hashira kagi; do kubectl wait --for=jsonpath='{.status.applied}'=true database/kumi-pg-$$db -n $(NS_INFRA) --timeout=2m; done

redpanda:
	$(HELM) redpanda redpanda/redpanda --version $(REDPANDA_VERSION) -n $(NS_INFRA) -f values/redpanda.yaml \
		--set 'external.addresses[0]=$(NODE_IP)'

valkey:
	$(HELM) valkey valkey/valkey --version $(VALKEY_VERSION) -n $(NS_INFRA) -f values/valkey.yaml

vault:
	$(HELM) vault hashicorp/vault --version $(VAULT_VERSION) -n $(NS_INFRA) -f values/vault.yaml

otel-collector:
	$(HELM) otel-collector open-telemetry/opentelemetry-collector --version $(OTEL_VERSION) -n $(NS_OBS) -f values/otel-collector.yaml

prometheus:
	$(HELM) prometheus prometheus-community/prometheus --version $(PROMETHEUS_VERSION) -n $(NS_OBS) -f values/prometheus.yaml

tempo:
	$(HELM) tempo grafana-community/tempo --version $(TEMPO_VERSION) -n $(NS_OBS) -f values/tempo.yaml

loki:
	$(HELM) loki grafana-community/loki --version $(LOKI_VERSION) -n $(NS_OBS) -f values/loki.yaml

grafana:
	$(HELM) grafana grafana-community/grafana --version $(GRAFANA_VERSION) -n $(NS_OBS) -f values/grafana.yaml

dev-issuer:
	helm dependency build charts/dev-issuer >/dev/null
	$(HELM) dev-issuer charts/dev-issuer -n $(NS_APPS) -f values/common.yaml -f values/dev-issuer.yaml \
		--set image.tag=$(TAG_DEV_ISSUER)

platform-hashira:
	helm dependency build $(CHARTS)/platform-hashira >/dev/null
	$(HELM) platform-hashira $(CHARTS)/platform-hashira -n $(NS_APPS) -f values/common.yaml -f values/platform-hashira.yaml \
		$(call KAGI_OVERLAY,platform-hashira) --set image.tag=$(TAG_PLATFORM_HASHIRA)

platform-kagi:
	helm dependency build $(CHARTS)/platform-kagi >/dev/null
	$(HELM) platform-kagi $(CHARTS)/platform-kagi -n $(NS_APPS) -f values/common.yaml -f values/platform-kagi.yaml \
		--set image.tag=$(TAG_PLATFORM_KAGI)

core-kura:
	helm dependency build $(CHARTS)/core-kura >/dev/null
	$(HELM) core-kura $(CHARTS)/core-kura -n $(NS_APPS) -f values/common.yaml -f values/core-kura.yaml \
		$(call KAGI_OVERLAY,core-kura) --set image.tag=$(TAG_CORE_KURA) \
		$(if $(KURA_DIRECT),--set components.ledger-api.expose.enabled=true --set components.query-api.expose.enabled=true)

edge-torii:
	helm dependency build $(CHARTS)/edge-torii >/dev/null
	$(HELM) edge-torii $(CHARTS)/edge-torii -n $(NS_APPS) -f values/common.yaml -f values/edge-torii.yaml \
		$(call KAGI_OVERLAY,edge-torii) --set image.tag=$(TAG_EDGE_TORII)

# core-kura alone in another namespace, against the dev infra by its in-cluster endpoints (values/core-kura-external.yaml).
NS_EXTERNAL := kura-byoc
PG_HOST := kumi-pg-rw.$(NS_INFRA).svc.cluster.local:5432
kura-external:
	kubectl create namespace $(NS_EXTERNAL) --dry-run=client -o yaml | kubectl apply -f - >/dev/null
	$(MAKE) -s pull-secret NS_APPS=$(NS_EXTERNAL) NS_INFRA=$(NS_EXTERNAL)
	kubectl create secret generic kura-byoc-app -n $(NS_EXTERNAL) --dry-run=client -o yaml \
		--from-literal=DATABASE_URL=postgres://kura_app:kura_app@$(PG_HOST)/kumi?sslmode=disable | kubectl apply -f - >/dev/null
	kubectl create secret generic kura-byoc-admin -n $(NS_EXTERNAL) --dry-run=client -o yaml \
		--from-literal=KURA_PARTITIONS_DATABASE_URL=postgres://kumi:kumi@$(PG_HOST)/kumi?sslmode=disable | kubectl apply -f - >/dev/null
	kubectl create secret generic kura-byoc-migrate -n $(NS_EXTERNAL) --dry-run=client -o yaml \
		--from-literal=DATABASE_URL=postgres://kumi:kumi@$(PG_HOST)/kumi?sslmode=disable | kubectl apply -f - >/dev/null
	helm dependency build $(CHARTS)/core-kura >/dev/null
	$(HELM) core-kura $(CHARTS)/core-kura -n $(NS_EXTERNAL) -f values/core-kura-external.yaml --set image.tag=$(TAG_CORE_KURA)

status:
	@helm list -A
	@kubectl get pods -A -o wide | grep -v kube-system

ports:
	@kubectl get svc -A --field-selector spec.type=LoadBalancer \
		-o custom-columns='NAMESPACE:.metadata.namespace,SERVICE:.metadata.name,PORTS:.spec.ports[*].port'

down:
	-helm uninstall core-kura -n kura-byoc
	-helm uninstall edge-torii core-kura platform-kagi platform-hashira dev-issuer -n $(NS_APPS)
	-helm uninstall grafana otel-collector loki tempo prometheus -n $(NS_OBS)
	-helm uninstall vault valkey redpanda kumi-postgres -n $(NS_INFRA)
	-helm uninstall cnpg -n $(NS_OPERATORS)
	-kubectl delete pvc --all -n $(NS_INFRA)
	-kubectl delete pvc --all -n $(NS_OBS)
