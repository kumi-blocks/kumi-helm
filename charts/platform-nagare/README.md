# platform-nagare

O Nagare, hub de streaming da plataforma: assinaturas de webhook, entrega assinada, novas tentativas, DLQ e reenvio (ADR-0020). As chaves comuns estão no [kumi-common](../kumi-common/README.md).

| Deployment | `RUN_MODE` | O que faz |
|---|---|---|
| `platform-nagare-api` | api | `/v1/subscriptions`, entregas, retry e replay |
| `platform-nagare-delivery-worker` | worker | consome os tópicos `kura.*`, despacha os webhooks e limpa entregas antigas |
| `platform-nagare-provisioner-worker` | worker | cria o schema do Nagare para os tenants pedidos pelo Hashira (ADR-0012) |

Hook: `platform-nagare-migrate` roda `migrate up` com `DATABASE_APP_ROLE=nagare_app`. O Nagare não cria tópicos: consome os do Kura e usa os `.dlq` deles.

## Valores que a instalação precisa dar

| Onde | Chave |
|---|---|
| `secretEnv` ou `existingSecret` | `DATABASE_URL` (role da aplicação), `NAGARE_VAULT_TOKEN`, `TENANCY_HASHIRA_CLIENT_SECRET` |
| `migrations.secretEnv` | `DATABASE_URL` do dono do banco |
| `components.provisioner-worker.secretEnv` | `NAGARE_PROVISIONER_DATABASE_URL` (dono) |
| `config` | `KAFKA_BROKERS`, `NAGARE_VAULT_ADDRESS`, `AUTH_JWKS_URL`, `AUTH_ISSUER`, `TENANCY_HASHIRA_URL`, `TENANCY_HASHIRA_TOKEN_URL`, `TENANCY_HASHIRA_CLIENT_ID` |
| `components.delivery-worker.config` | `NAGARE_EGRESS_DENY_CIDRS` com as faixas de pods e services do cluster |
| `egress.internet.enabled` | `false` para entregar só aos receptores de `egress.to`, sem a regra da internet (o ambiente dev) |
| `egress.to` | regras de saída para Postgres, Redpanda, Vault, Hashira, o emissor de token e o coletor OTel |

O token do Vault precisa da política com `encrypt` e `decrypt` na chave `transit/keys/nagare-webhook-secrets`, criada com `derived=true`.

## Rede

A API só aceita tráfego do `edge-envoy` e do próprio release. O `delivery-worker` tem também uma política de saída (`egress`): DNS, a internet fora das faixas privadas e reservadas nas portas 443 e 1024 a 65535, e o que estiver em `egress.to`. É a segunda camada contra SSRF; a primeira é a checagem do IP em cada conexão. A memória somada das requests é de 104 Mi.

```sh
helm install platform-nagare oci://ghcr.io/kumi-labs/charts/platform-nagare --version 0.1.0 -n kumi -f valores.yaml
```
