# The dev environment on the k3s cluster: every release in order, with helm upgrade --install.
# Infra goes first as releases of its own, then the Kumi blocks. See README.md.
KUBECONFIG ?= $(HOME)/.kube/kumi-dev.yaml
export KUBECONFIG

AUTH ?= dev-issuer
# KURA_DIRECT=1 also publishes the Kura APIs on the node (8120, 8121), bypassing Envoy. Off by default (ADR-0014).
KURA_DIRECT ?=
TIMEOUT ?= 10m

# Dev credentials, the same throwaway values as the compose stack (the local profiles and tools expect them).
# They live only in the Secrets that make dev-secrets creates; the values files name those Secrets. Override any
# of them from the environment.
PG_OWNER_PASSWORD ?= kumi
KURA_APP_PASSWORD ?= kura_app
HASHIRA_APP_PASSWORD ?= hashira_app
KAGI_APP_PASSWORD ?= kagi_app
VAULT_DEV_TOKEN ?= kumi-dev-root
DEV_ISSUER_CLIENT_SECRET ?= dev-only
KAGI_TENANCY_CLIENT_SECRET ?= dev-platform-tenancy
KAGI_EDGE_CLIENT_SECRET ?= dev-platform-edge
WORKSPACE ?= $(abspath ../../..)
KAGI_BOOTSTRAP ?= $(WORKSPACE)/services/platform-kagi/config/kagi-bootstrap.yaml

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
PG_HOST := kumi-pg-rw.$(NS_INFRA).svc.cluster.local:5432
PG_URL = postgres://$(1):$(2)@$(PG_HOST)/$(3)?sslmode=disable
APPLY_SECRET = kubectl create secret generic $(1) -n $(2) --dry-run=client -o yaml $(3) | kubectl apply -f - >/dev/null
HELM := helm upgrade --install --wait --timeout $(TIMEOUT)
KAGI_OVERLAY = $(if $(filter kagi,$(AUTH)),-f values/auth-kagi/$(1).yaml)

.PHONY: up infra observability apps repos namespaces pull-secret dev-secrets edge-cert \
	cnpg postgres redpanda valkey vault otel-collector prometheus tempo loki grafana \
	dev-issuer platform-hashira platform-kagi core-kura edge-torii kura-external status ports down

up: infra observability apps

infra: repos namespaces pull-secret dev-secrets cnpg postgres redpanda valkey vault

observability: repos namespaces prometheus tempo loki otel-collector grafana

apps: namespaces pull-secret dev-secrets edge-cert dev-issuer platform-hashira platform-kagi core-kura edge-torii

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

# Every Secret the dev values name. The Kagi bootstrap is the platform-kagi repo's dev fixture plus the platform
# client Torii uses under AUTH=kagi, until that client is in the repo's file.
dev-secrets: namespaces
	@for r in kumi:$(PG_OWNER_PASSWORD) kura_app:$(KURA_APP_PASSWORD) hashira_app:$(HASHIRA_APP_PASSWORD) kagi_app:$(KAGI_APP_PASSWORD); do \
		kubectl create secret generic kumi-pg-dev-$$(echo $${r%%:*} | tr _ -) -n $(NS_INFRA) --type=kubernetes.io/basic-auth \
			--from-literal=username=$${r%%:*} --from-literal=password=$${r#*:} --dry-run=client -o yaml \
		| kubectl label --local -f - cnpg.io/reload=true -o yaml | kubectl apply -f - >/dev/null; done
	@$(call APPLY_SECRET,vault-dev,$(NS_INFRA),--from-literal=root-token=$(VAULT_DEV_TOKEN))
	@$(call APPLY_SECRET,core-kura-env,$(NS_APPS),--from-literal=DATABASE_URL='$(call PG_URL,kura_app,$(KURA_APP_PASSWORD),kumi)' \
		--from-literal=TENANCY_HASHIRA_CLIENT_SECRET=$(DEV_ISSUER_CLIENT_SECRET))
	@$(call APPLY_SECRET,core-kura-env-kagi,$(NS_APPS),--from-literal=DATABASE_URL='$(call PG_URL,kura_app,$(KURA_APP_PASSWORD),kumi)' \
		--from-literal=TENANCY_HASHIRA_CLIENT_SECRET=$(KAGI_TENANCY_CLIENT_SECRET))
	@$(call APPLY_SECRET,core-kura-admin,$(NS_APPS),--from-literal=KURA_PARTITIONS_DATABASE_URL='$(call PG_URL,kumi,$(PG_OWNER_PASSWORD),kumi)' \
		--from-literal=KURA_PROVISIONER_DATABASE_URL='$(call PG_URL,kumi,$(PG_OWNER_PASSWORD),kumi)')
	@$(call APPLY_SECRET,core-kura-db-owner,$(NS_APPS),--from-literal=DATABASE_URL='$(call PG_URL,kumi,$(PG_OWNER_PASSWORD),kumi)')
	@$(call APPLY_SECRET,platform-hashira-env,$(NS_APPS),--from-literal=DATABASE_URL='$(call PG_URL,hashira_app,$(HASHIRA_APP_PASSWORD),hashira)')
	@$(call APPLY_SECRET,platform-hashira-db-owner,$(NS_APPS),--from-literal=DATABASE_URL='$(call PG_URL,kumi,$(PG_OWNER_PASSWORD),hashira)')
	@$(call APPLY_SECRET,platform-kagi-env,$(NS_APPS),--from-literal=DATABASE_PASSWORD=$(KAGI_APP_PASSWORD) \
		--from-literal=DATABASE_MIGRATION_PASSWORD=$(PG_OWNER_PASSWORD) --from-literal=KAGI_VAULT_TOKEN=$(VAULT_DEV_TOKEN))
	@$(call APPLY_SECRET,edge-torii-env,$(NS_APPS),--from-literal=TENANCY_HASHIRA_CLIENT_SECRET=$(DEV_ISSUER_CLIENT_SECRET))
	@$(call APPLY_SECRET,edge-torii-env-kagi,$(NS_APPS),--from-literal=TENANCY_HASHIRA_CLIENT_SECRET=$(KAGI_EDGE_CLIENT_SECRET))
	@test -f $(KAGI_BOOTSTRAP) || { echo "missing $(KAGI_BOOTSTRAP); set WORKSPACE or KAGI_BOOTSTRAP"; exit 1; }
	@KAGI_EDGE_CLIENT_SECRET='$(KAGI_EDGE_CLIENT_SECRET)' python3 -c 'import os, sys, yaml; \
		d = yaml.safe_load(open(sys.argv[1])); cid = "01990000-0000-7000-8000-000000000001.edge-torii"; \
		d["clients"] = [c for c in d["clients"] if c["client_id"] != cid] + [{"client_id": cid, \
			"secret": os.environ["KAGI_EDGE_CLIENT_SECRET"], "name": "Platform edge (Torii)", \
			"grant_types": ["client_credentials"], "scopes": ["hashira:entitlements:read"]}]; \
		yaml.safe_dump(d, sys.stdout, sort_keys=False)' $(KAGI_BOOTSTRAP) \
	| kubectl create secret generic platform-kagi-bootstrap -n $(NS_APPS) --from-file=kagi-bootstrap.yaml=/dev/stdin \
		--dry-run=client -o yaml | kubectl apply -f - >/dev/null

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
kura-external:
	kubectl create namespace $(NS_EXTERNAL) --dry-run=client -o yaml | kubectl apply -f - >/dev/null
	$(MAKE) -s pull-secret NS_APPS=$(NS_EXTERNAL) NS_INFRA=$(NS_EXTERNAL)
	kubectl create secret generic kura-byoc-app -n $(NS_EXTERNAL) --dry-run=client -o yaml \
		--from-literal=DATABASE_URL='$(call PG_URL,kura_app,$(KURA_APP_PASSWORD),kumi)' | kubectl apply -f - >/dev/null
	kubectl create secret generic kura-byoc-admin -n $(NS_EXTERNAL) --dry-run=client -o yaml \
		--from-literal=KURA_PARTITIONS_DATABASE_URL='$(call PG_URL,kumi,$(PG_OWNER_PASSWORD),kumi)' | kubectl apply -f - >/dev/null
	kubectl create secret generic kura-byoc-migrate -n $(NS_EXTERNAL) --dry-run=client -o yaml \
		--from-literal=DATABASE_URL='$(call PG_URL,kumi,$(PG_OWNER_PASSWORD),kumi)' | kubectl apply -f - >/dev/null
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
