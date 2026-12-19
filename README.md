# kumi-helm

Charts Helm da Kumi: um por serviço e os de infra mínima de um ambiente. Quem instala é o Argo CD do ambiente, pelo `kumi-gitops`, que lê os charts deste repositório pelo caminho no git (sem registry de charts) e aplica os values de cada ambiente.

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

## Como um serviço recebe o ambiente

Os values de um serviço só nomeiam Secrets; quem os preenche é o ambiente (`kumi-secrets` no dev, o gerenciador da nuvem do cliente no BYOC).

- `database`: host, banco, `passwordSecret` e os roles; `urls` monta cada variável de conexão (URL ou DSN) com a senha lida por `secretKeyRef`.
- `keys`: o provedor do `kumi-keys` e, no `local`, o Secret com os anéis e as chaves de cifra, montado em `/etc/kumi/keys`.
- `license`: o Secret com `license.jwt`, montado em `/etc/kumi/license`.
- `tenancy`: `kafka` (SaaS, com o Kanri) ou `file` (BYOC, com o `tenants.json` de um Secret).
- `envFromSecrets`: Secrets lidos inteiros por `envFrom`.
- `route`: um HTTPRoute no Gateway, com os hostnames e os caminhos.
- `config`: variáveis do serviço; aceitam template (`{{ .Values.global.domain }}`).

## Checagens

```sh
make check   # helm lint --strict e helm template de cada chart com o seu ci/ci-values.yaml
```

O CI (`.github/workflows/ci.yml`) roda o mesmo em todo PR e push na `develop`.
