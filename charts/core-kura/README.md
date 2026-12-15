# core-kura

O ledger Kura (bloco `core`). As chaves comuns estão no [kumi-common](../kumi-common/README.md).

| Deployment | `RUN_MODE` | O que faz |
|---|---|---|
| `core-kura-ledger-api` | api | escrita (`KURA_API_SURFACES=write`) |
| `core-kura-query-api` | api | leituras da projeção (`KURA_API_SURFACES=read`) |
| `core-kura-outbox-worker` | worker | relay do outbox para o Kafka |
| `core-kura-projector-worker` | worker | projeção de leitura |
| `core-kura-holds-worker` | worker | cancela holds vencidos e devolve o saldo (ADR-0018) |
| `core-kura-scheduler-worker` | worker | lança as transações agendadas no horário (ADR-0026) |
| `core-kura-closing-worker` | worker | fecha o dia de cada ledger e confere o fechamento (ADR-0026) |
| `core-kura-partitions-worker` | worker | partições mensais (precisa do dono do banco) |
| `core-kura-provisioner-worker` | worker | provisiona tenants pedidos pelo Hashira (ADR-0012) |

Hooks: `core-kura-topics` cria os tópicos `kura.*` e `core-kura-migrate` roda `migrate up` com `DATABASE_APP_ROLE=kura_app`.

## Valores que a instalação precisa dar

| Onde | Chave |
|---|---|
| `secretEnv` ou `existingSecret` | `DATABASE_URL` (role da aplicação) |
| `migrations.secretEnv` | `DATABASE_URL` do dono do banco |
| `components.partitions-worker.secretEnv` | `KURA_PARTITIONS_DATABASE_URL` (dono) |
| `components.provisioner-worker.secretEnv` | `KURA_PROVISIONER_DATABASE_URL` (dono) |
| `config` | `KAFKA_BROKERS`, `AUTH_JWKS_URL`, `AUTH_ISSUER` e, com `TENANCY_SOURCE=hashira`, `TENANCY_HASHIRA_URL`, `TENANCY_HASHIRA_TOKEN_URL`, `TENANCY_HASHIRA_CLIENT_ID` (o segredo vai em `secretEnv`) |

O padrão é o modo multi-tenant (`TENANCY_SOURCE=hashira`, `TENANCY_MODE=shared`). Para BYOC: `TENANCY_SOURCE=static`, `TENANCY_MODE=single`, `TENANCY_TENANT_ID` e `TENANCY_SCHEMA`.

## Rede

As APIs só aceitam tráfego do `edge-envoy` (qualquer namespace com os rótulos dele) e do próprio release. `components.ledger-api.expose.enabled` e `components.query-api.expose.enabled` publicam o Kura direto, fora do Envoy (portas 8120 e 8121); ficam desligados por padrão (ADR-0014).

```sh
helm install core-kura oci://ghcr.io/kumi-labs/charts/core-kura --version 0.1.0 -n kumi -f valores.yaml
```
