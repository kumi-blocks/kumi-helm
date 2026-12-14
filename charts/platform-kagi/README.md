# platform-kagi

O servidor de autorização Kagi (OAuth 2.1 e OIDC, chaves no Vault Transit; ADR-0013). Imagem Java. As chaves comuns estão no [kumi-common](../kumi-common/README.md).

| Deployment | `RUN_MODE` | O que faz |
|---|---|---|
| `platform-kagi-auth-api` | api | `/oauth2/*`, `/.well-known/*`, `/v1/*` |
| `platform-kagi-worker` | worker | rotação de chaves e relay de `kagi.key.v1` |

Hook: `platform-kagi-topics` (`kagi.key.v1`). Não há job de migração: o Kagi roda o Flyway ao subir (`MIGRATE_ON_START=true` no `auth-api`), com o usuário de migração. Por isso `migrations.enabled` é `false`.

## Valores que a instalação precisa dar

| Onde | Chave |
|---|---|
| `config` | `DATABASE_JDBC_URL`, `DATABASE_USER`, `DATABASE_MIGRATION_USER`, `KAFKA_BROKERS`, `KAGI_ISSUER`, `AUTH_ISSUER`, `KAGI_VAULT_ADDRESS`, `TENANCY_TENANTS` |
| `secretEnv` ou `existingSecret` | `DATABASE_PASSWORD`, `DATABASE_MIGRATION_PASSWORD`, `KAGI_VAULT_TOKEN` |
| `components.auth-api.files` | o bootstrap de clientes (`KAGI_BOOTSTRAP_FILE=/config/<arquivo>`), quando houver |

A JVM usa `-XX:MaxRAMPercentage=75`, então o limite de memória (768Mi) define o heap. A sonda de startup espera até 5 minutos.

## Rede

A API aceita tráfego de pods com `app.kubernetes.io/part-of: kumi`. `components.auth-api.expose.enabled` publica a API e a admin (8110 e 8111); desligado por padrão.
