# edge-torii

A borda (ADR-0014): o Envoy e o Torii (ext_authz e rate limit). As chaves comuns estão no [kumi-common](../kumi-common/README.md).

| Deployment | O que faz |
|---|---|
| `edge-envoy` | TLS, roteamento por bloco; imagem `edge-envoy` (configuração embutida) |
| `edge-torii-authz-api` | `envoy.service.auth.v3.Authorization` em gRPC 9001 |
| `edge-torii-ratelimit-api` | `envoy.service.ratelimit.v3` em gRPC 9002, cotas no Valkey |

Sem hooks: a borda não tem banco nem tópicos próprios (consome `hashira.tenant.v1` e `kagi.key.v1`).

## Valores que a instalação precisa dar

| Onde | Chave |
|---|---|
| `config` | `AUTH_JWKS_URL`, `AUTH_ISSUER`, `KAFKA_BROKERS`, `TENANCY_HASHIRA_URL`, `TENANCY_HASHIRA_TOKEN_URL`, `TENANCY_HASHIRA_CLIENT_ID`, `TORII_VALKEY_ADDR` |
| `secretEnv` ou `existingSecret` | `TENANCY_HASHIRA_CLIENT_SECRET` |
| `files` | tenants estáticos (`TORII_STATIC_TENANTS_FILE=/config/<arquivo>`), opcional |
| Secret `edge-envoy-tls` | `tls.crt` e `tls.key`, montados em `/etc/envoy/certs` (o nome está em `components.envoy.extraVolumes`) |

O Envoy tem `inheritConfig: false`: não recebe a configuração do Torii.

## Isolamento da borda

A borda roda separada do ledger, com limites de CPU próprios (1 core por componente, 500m no rate limit) e ganchos em `componentDefaults` para fixá-la em nós dela: `nodeSelector`, `tolerations`, `affinity` e `priorityClassName`. Exemplo, com um pool `edge` com taint:

```yaml
componentDefaults:
  nodeSelector: {kumi.dev/pool: edge}
  tolerations:
    - {key: kumi.dev/pool, operator: Equal, value: edge, effect: NoSchedule}
```

## Rede

O Envoy é publicado por `components.envoy.expose` (LoadBalancer 8443, ligado por padrão). Os Services do Torii e do Kura precisam estar no mesmo namespace, com os nomes `edge-torii-authz-api`, `edge-torii-ratelimit-api`, `core-kura-ledger-api` e `core-kura-query-api`, que a configuração do Envoy usa.
