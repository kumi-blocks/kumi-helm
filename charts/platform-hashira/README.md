# platform-hashira

O control plane Hashira: cadastro de tenants, entitlements e a saga de provisionamento (ADR-0010, ADR-0012). As chaves comuns estão no [kumi-common](../kumi-common/README.md).

| Deployment | `RUN_MODE` | O que faz |
|---|---|---|
| `platform-hashira-tenants-api` | api | `/v1/tenants` e entitlements |
| `platform-hashira-outbox-worker` | worker | relay do outbox (`HASHIRA_WORKERS=relay`) |
| `platform-hashira-provisioner-worker` | worker | saga de provisionamento (`HASHIRA_WORKERS=provisioner`) |

Hooks: `platform-hashira-topics` (`hashira.tenant.v1`, `hashira.provisioning.*`) e `platform-hashira-migrate` (`DATABASE_APP_ROLE=hashira_app`).

## Valores que a instalação precisa dar

| Onde | Chave |
|---|---|
| `secretEnv` ou `existingSecret` | `DATABASE_URL` (role da aplicação, banco `hashira`) |
| `migrations.secretEnv` | `DATABASE_URL` do dono do banco |
| `config` | `KAFKA_BROKERS`, `AUTH_JWKS_URL`, `AUTH_ISSUER` |

O Hashira roda em `TENANCY_MODE=single`, com o tenant da plataforma (`TENANCY_TENANT_ID`) e o schema `hashira`.

## Rede

O Hashira não fica atrás do Envoy (ADR-0014). A API só aceita tráfego de pods com `app.kubernetes.io/part-of: kumi`, de qualquer namespace. `components.tenants-api.expose.enabled` publica a API e a admin (8100 e 8101) para operação; desligado por padrão.
