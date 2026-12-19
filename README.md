# kumi-helm

Charts Helm da Kumi: um por serviço e os de infra mínima de um ambiente. Serve a todos os módulos da Kumi (Kagi, Kanri, Kura, Nagare, Kiroku e Mado) e à infra de que eles dependem. Quem instala é o Argo CD do ambiente, pelo `kumi-gitops`, que lê os charts deste repositório pelo caminho no git (sem registry de charts) e aplica os values de cada ambiente.

## Objetivo

- Descrever como cada serviço roda no Kubernetes, com um chart de biblioteca só (`kumi-common`) para todos.
- Subir a infra mínima de um ambiente de dev a partir de um cluster vazio: segredos, Postgres, Kafka, object storage, gateway e observabilidade.
- Servir ao BYOC sem mudança de chart: no cliente, os mesmos charts de serviço recebem Secrets e Postgres da nuvem dele (ADR 35 e ADR 36).

Os values de cada ambiente ficam no `kumi-gitops`, não aqui. Os values deste repositório são os padrões de cada chart.

| Chart | O que é |
|---|---|
| `kumi-common` | biblioteca: Deployments por `RUN_MODE`, Services, ConfigMaps, HTTPRoute, NetworkPolicy, HPA/PDB e o Job de migração. Os charts de serviço só chamam `kumi.all` |
| `platform-kagi`, `platform-kanri`, `core-kura`, `platform-nagare`, `platform-kiroku`, `platform-mado` | um por serviço, cada um com um componente `server` em `RUN_MODE=all` |
| `kumi-secrets` | os Secrets do ambiente: gera no cluster o que falta (senhas, chaves EC P-256, chaves AES) e nunca muda o que existe (ADR 35) |
| `kumi-postgres` | um `Cluster` do CloudNativePG (ADR 36) |
| `kumi-provision` | Jobs idempotentes: roles, bancos e schemas no Postgres, e os tópicos no Kafka (ADR 36) |
| `kumi-objectstore` | SeaweedFS num pod, S3 com object lock, SSE-S3 e lifecycle; cria os buckets e um usuário por serviço |
| `kumi-gateway` | GatewayClass, EnvoyProxy e o Gateway onde os HTTPRoute dos serviços se ligam |
| `kumi-lgtm` | `grafana/otel-lgtm` num pod, o destino de observabilidade do dev (ADR 37) |

## Configuração: como um serviço recebe o ambiente

Os values de um serviço só nomeiam Secrets; quem os preenche é o ambiente (`kumi-secrets` no dev, o gerenciador da nuvem do cliente no BYOC).

- `database`: host, banco, `passwordSecret` e os roles; `urls` monta cada variável de conexão (URL ou DSN) sem senha; a de cada usuário é um arquivo montado do `passwordSecret`, lido pelo serviço em `KUMI_DB_PASSWORD_DIR`.
- `keys`: o provedor do `kumi-keys` e, no `local`, o Secret com os anéis e as chaves de cifra, montado em `/etc/kumi/keys`.
- `license`: o Secret com `license.jwt`, montado em `/etc/kumi/license`.
- `tenancy`: `kafka` (SaaS, com o Kanri) ou `file` (BYOC, com o `tenants.json` de um Secret).
- `envFromSecrets`: Secrets lidos inteiros por `envFrom`.
- `route`: um HTTPRoute no Gateway, com os hostnames e os caminhos.
- `config`: variáveis do serviço; aceitam template (`{{ .Values.global.domain }}`).

## Rodar

Os charts não rodam sozinhos: o `kumi-gitops` instala todos num cluster, em ondas (`bootstrap/up.sh` ou `local/up.sh` de lá). Para ver o que um chart gera:

```sh
make deps
helm template demo charts/core-kura -f charts/core-kura/ci/ci-values.yaml
```

## Testar

| Alvo | O que faz |
|---|---|
| `make deps` | `helm dependency build` nos charts que dependem do `kumi-common` |
| `make lint` | `helm lint --strict` de cada chart, com o seu `ci/ci-values.yaml` quando ele existe |
| `make render` | `helm template` de cada chart de aplicação, como o Argo CD faz |
| `make check` | `lint` e `render` |

O CI (`.github/workflows/ci.yml`) roda `make check` em todo PR e push na `develop`, com o Helm 4.

## ADRs

- [07: Isolamento dos dados por tenant](https://github.com/kumi-blocks/architecture/blob/develop/adr/07-dados-isolamento-por-tenant.md)
- [22: Chave de assinatura da licença e pacote do BYOC](https://github.com/kumi-blocks/architecture/blob/develop/adr/22-chave-da-licenca-e-pacote-do-byoc.md)
- [33: `kumi-storage`, object storage unificado](https://github.com/kumi-blocks/architecture/blob/develop/adr/33-kumi-storage-object-storage-unificado.md)
- [35: Segredos do ambiente](https://github.com/kumi-blocks/architecture/blob/develop/adr/35-segredos-do-ambiente.md)
- [36: Postgres do ambiente](https://github.com/kumi-blocks/architecture/blob/develop/adr/36-postgres-do-ambiente.md)
- [37: Observabilidade do ambiente](https://github.com/kumi-blocks/architecture/blob/develop/adr/37-observabilidade-do-ambiente.md)
