# kumi-helm

Charts Helm dos blocos da Kumi e a composição do ambiente de dev no Kubernetes (k3s). A decisão está no ADR-0015, no workspace (`docs/adr/0015-kubernetes-helm-e-ambientes.md`).

## Layout

| Caminho | O que é |
|---|---|
| `charts/kumi-common` | chart de biblioteca: Deployments por `RUN_MODE`, Services, ConfigMap/Secret, HPA/PDB, NetworkPolicy e os jobs de tópicos e migração. Os blocos só chamam os templates dele |
| `charts/core-kura` | Kura: `core-kura-ledger-api`, `core-kura-query-api` e os workers `outbox`, `projector`, `partitions` e `provisioner` |
| `charts/platform-hashira` | Hashira: `platform-hashira-tenants-api` e os workers `outbox` e `provisioner` |
| `charts/platform-kagi` | Kagi: `platform-kagi-auth-api` e `platform-kagi-worker` |
| `charts/edge-torii` | borda: `edge-envoy`, `edge-torii-authz-api` e `edge-torii-ratelimit-api` |
| `charts/kumi-postgres` | Postgres no CloudNativePG: cluster, roles, bancos e o Service externo |
| `environments/dev` | o ambiente de dev: `Makefile`, valores de cada release e o chart do `dev-issuer` (só dev) |
| `scripts/` | `gen-schema.py` (gera os `values.schema.json`) e `build-dev-images.sh` (imagens de dev) |

O nome de cada Deployment segue `[bloco]-[nome]-[serviço]-[api|worker]`: o chart se chama `<bloco>-<nome>` e cada componente em `components` vira `<chart>-<componente>`, com o `RUN_MODE` e a configuração dele.

## Charts

```sh
make check     # schema gerado, helm lint --strict, ct lint e helm unittest
make package   # .dist/*.tgz
make push      # check + package + push para oci://ghcr.io/kumi-labs/charts (login com o token do gh)
```

- Versão: `version` no `Chart.yaml` de cada chart (SemVer). Mudou template ou valor padrão, sobe a versão; o `appVersion` é a versão do serviço.
- `values.schema.json`: os quatro blocos e o `dev-issuer` compartilham um schema, gerado por `scripts/gen-schema.py` (`make schema`). Não edite o JSON à mão; o CI roda `--check`. O `kumi-postgres` tem o seu.
- Testes: `charts/*/tests` (helm-unittest). Depois de mexer no `kumi-common`, rode `make deps` (os blocos levam uma cópia dele em `charts/`).
- CI: `.github/workflows/ci.yml` chama o `helm-ci.yml` do `kumi-tools` (mesmas versões de helm, helm-unittest e ct) e confere o schema.
- Instalar do GHCR: `helm install core-kura oci://ghcr.io/kumi-labs/charts/core-kura --version 0.1.0 -f meus-valores.yaml`.

## Ambiente de dev

O ambiente de dev é um k3s de um nó (Traefik desligado; servicelb e local-path ligados). O kubeconfig fica em `~/.kube/kumi-dev.yaml` (contexto `kumi-dev`); o `Makefile` usa só esse arquivo e nunca mexe no kubeconfig padrão.

```sh
cd environments/dev
make up            # infra, observabilidade e apps, nessa ordem
make apps          # só os blocos (o mesmo para infra, observability ou um release: make core-kura)
make status        # releases e pods
make ports         # os LoadBalancers e as portas
make down          # remove os releases (os PVCs ficam)
```

Variáveis:

- `AUTH=kagi` faz Kura, Hashira e Torii confiarem no Kagi em vez do `dev-issuer` (`values/auth-kagi/`). O padrão é `dev-issuer`.
- `KURA_DIRECT=1` publica as APIs do Kura no nó (8120, 8121), sem passar pelo Envoy. Desligado por padrão (ADR-0014).
- `TIMEOUT` (padrão `10m`) do `helm --wait`.

### Provisório: o Argo CD assume

Este `Makefile` é provisório. O estado desejado de cada ambiente vai para o repositório `kumi-labs/kumi-gitops`, aplicado pelo Argo CD (KUM-72, ADR-0015), e este repositório fica só com os charts. Por isso:

- `values/` tem um arquivo por release, sem segredo: os valores só nomeiam Secrets. Esses arquivos viram os valores das `Application`;
- `make dev-secrets` cria todos os Secrets que os valores nomeiam, com os mesmos valores descartáveis do compose (o perfil `local` dos serviços e o `make token` dependem deles). Qualquer um pode ser trocado por variável de ambiente (`PG_OWNER_PASSWORD`, `KURA_APP_PASSWORD`, `VAULT_DEV_TOKEN`…, no topo do `Makefile`). O mecanismo de segredos do KUM-72 substitui esse alvo;
- não há helmfile: seria uma segunda ferramenta de aplicação, e o Argo CD substitui as duas.

| Secret (namespace) | Conteúdo | Usado por |
|---|---|---|
| `kumi-pg-dev-<role>` (`kumi-infra`) | `username`, `password` (basic-auth) | `kumi-postgres` (dono e roles) |
| `vault-dev` (`kumi-infra`) | `root-token` | `vault` (token root do modo dev) |
| `core-kura-env`, `core-kura-env-kagi` | `DATABASE_URL`, `TENANCY_HASHIRA_CLIENT_SECRET` | `core-kura` (o `-kagi` com `AUTH=kagi`) |
| `core-kura-admin` | `KURA_PARTITIONS_DATABASE_URL`, `KURA_PROVISIONER_DATABASE_URL` | workers de partição e provisionamento |
| `core-kura-db-owner`, `platform-hashira-db-owner` | `DATABASE_URL` do dono | migrações |
| `platform-hashira-env` | `DATABASE_URL` | `platform-hashira` |
| `platform-kagi-env` | `DATABASE_PASSWORD`, `DATABASE_MIGRATION_PASSWORD`, `KAGI_VAULT_TOKEN` | `platform-kagi` |
| `platform-kagi-bootstrap` | `kagi-bootstrap.yaml` (clientes e usuários de dev) | `platform-kagi-auth-api`, montado em `/etc/kagi` |
| `edge-torii-env`, `edge-torii-env-kagi` | `TENANCY_HASHIRA_CLIENT_SECRET` | `edge-torii` |

O `platform-kagi-bootstrap` vem do `config/kagi-bootstrap.yaml` do repo `platform-kagi` (variável `WORKSPACE`, padrão a pasta acima do `kumi-helm`). Com `AUTH=kagi`, o Torii usa o cliente `…0001.edge-torii` desse arquivo; atualize o checkout do `platform-kagi` antes do `make dev-secrets`.

### Releases

| Namespace | Release | Chart |
|---|---|---|
| `cnpg-system` | `cnpg` | `cnpg/cloudnative-pg` 0.30.0 |
| `kumi-infra` | `kumi-postgres` | `charts/kumi-postgres` (Postgres 18) |
| `kumi-infra` | `redpanda` | `redpanda/redpanda` 26.3.2, com o Console |
| `kumi-infra` | `valkey` | `valkey/valkey` 1.1.1 |
| `kumi-infra` | `vault` | `hashicorp/vault` 0.35.0, modo dev, com o `transit` ligado |
| `kumi-observability` | `prometheus`, `tempo`, `loki`, `otel-collector`, `grafana` | `prometheus-community`, `grafana-community` e `open-telemetry`; as regras de `deploy/observability` e os datasources do compose |
| `kumi` | `dev-issuer`, `platform-hashira`, `platform-kagi`, `core-kura`, `edge-torii` | os charts deste repo |

Todos os blocos ficam no namespace `kumi`, com os nomes de Service acima: a configuração do Envoy (na imagem `edge-envoy`) usa nomes curtos como `core-kura-ledger-api:8080`.

### Portas na rede local

Todas no IP do nó (`<dev-host>`), por Services `LoadBalancer` do servicelb.

| Porta | Serviço | Observação |
|---|---|---|
| 8443 | Envoy (`edge-envoy`) | HTTPS, única entrada dos blocos |
| 8085 | `dev-issuer` | JWKS e `/oauth2/token`, só dev |
| 8100 / 8101 | Hashira API / admin | |
| 8110 / 8111 | Kagi API / admin | OAuth 2.1 e OIDC |
| 8120 / 8121 | Kura ledger / query | só com `KURA_DIRECT=1` |
| 5432 | Postgres (primário) | usuário `kumi`, bancos `kumi`, `hashira`, `kagi` |
| 6379 | Valkey | |
| 19092 | Kafka (Redpanda, listener externo) | anuncia o IP do nó |
| 9644 | Admin API do Redpanda | `rpk -X admin.hosts=<dev-host>:9644` |
| 8088 | Redpanda Console | |
| 8200 | Vault (API e UI) | token no Secret `vault-dev` |
| 3000 | Grafana | anônimo como Admin |
| 9090 | Prometheus | |
| 4317 / 4318 | OTLP gRPC / HTTP | para processos rodando fora do cluster |

Do Mac:

```sh
psql "postgres://kumi:kumi@<dev-host>:5432/kumi"
valkey-cli -h <dev-host> ping
kcat -b <dev-host>:19092 -L
rpk topic list -X brokers=<dev-host>:19092
TOKEN=$(make -s -C <workspace> token)
curl -sk -H "Authorization: Bearer $TOKEN" https://<dev-host>:8443/ledger/v1/ledgers
```

O `make token` continua local: a chave do `dev-issuer` vem de uma semente fixa. O JWKS só publica os tenants de `DEV_ISSUER_TENANTS` (`values/dev-issuer.yaml`); para testar um tenant novo, acrescente o id ali.

O certificado do Envoy é autoassinado (`make edge-cert`), com o IP do nó e `localhost` no SAN; a chave fica em `environments/dev/.secrets/` (ignorado pelo git). Para um nome DNS, `make edge-cert DEV_DNS=<nome>` depois de apagar o `.secrets/`. Para validar: `curl --cacert environments/dev/.secrets/tls.crt …`.

### Imagens

As imagens são construídas no host de dev a partir do workspace sincronizado e publicadas como `ghcr.io/kumi-labs/<serviço>:dev-<sha>` (`-dirty` se o repo tinha mudanças):

```sh
scripts/build-dev-images.sh <workspace> [imagem…]   # precisa de DEV_HOST no ambiente
```

O script roda o `make dev-sync` do workspace, constrói com o `Dockerfile` de cada repo (os de Go recebem o token do `gh` como secret do BuildKit, por variável de ambiente, sem arquivo), publica com o `docker login` que o host já tem no ghcr.io e grava as tags em `environments/dev/images.mk`, que o `Makefile` lê.

### Pull secret

Os pacotes do GHCR são privados. O `make pull-secret` (chamado por `infra` e `apps`) cria o Secret `ghcr-pull` (`kubernetes.io/dockerconfigjson`) em `kumi-infra` e `kumi`, com `GHCR_USER`/`GHCR_TOKEN` ou, sem eles, o usuário e o token do `gh`. O token vai por stdin para o `kubectl`; o Secret nunca vai para o git. Todos os charts recebem `imagePullSecrets: [ghcr-pull]` por `values/common.yaml`, e o CloudNativePG também (a imagem do Postgres vem do ghcr.io). O token do `gh` expira com a sessão; quando os pulls falharem, rode `make pull-secret` de novo.

### Configuração dos serviços

Cada bloco recebe as variáveis que já lê hoje por ConfigMap (`config`) e pelos Secrets de `make dev-secrets` (`existingSecret`), via `envFrom`. Todos os workloads recebem `KUMI_ENV=dev` (KUM-70), então o perfil `dev` de cada imagem completa o que faltar; o que o chart define vence. Arquivos sem segredo (os tenants estáticos do Torii) entram por `files` e são montados em `/config`; o bootstrap do Kagi vem de um Secret.

### Outra instalação do Kura (BYOC)

`make kura-external` instala só o `core-kura` no namespace `kura-byoc`, como um cliente BYOC faria (`TENANCY_MODE=single`, tenant `…0ff`, schema `kura_byoc`). Ele aponta para o Postgres e o Redpanda do dev pelos nomes completos de DNS e lê as credenciais de Secrets já existentes (`existingSecret`), que o alvo cria e que no cliente viriam do External Secrets. O relay e o projector ficam desligados porque o Redpanda é o mesmo da instalação principal; num cliente, com broker próprio, eles ficam ligados.

### Recursos

O nó tem cerca de 7,5 GB de RAM e 8 CPUs. Cada componente tem requests baixos (20-100m, 48-512Mi) e limites que cabem juntos. O Redpanda usa 1 core e 1 GiB, Kagi 512-768Mi, e Postgres, Loki, Tempo e Prometheus usam 5Gi de disco cada (local-path).
