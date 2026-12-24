# kumi-common

Chart de biblioteca dos serviços da Kumi. Cada chart de serviço depende dele (`file://../kumi-common`) e tem um template só:

```yaml
{{ include "kumi.all" . }}
```

`kumi.all` gera a ServiceAccount, os ConfigMaps, os Deployments, os Services, HPA e PDB, as NetworkPolicies, o Job de migração e os HTTPRoutes.

## Modelo

Cada entrada de `components` vira um Deployment `<chart>-<componente>` com `RUN_MODE` igual a `runMode`. `componentDefaults` é mesclado em todos; o componente vence.

## Valores do chart

| Chave | O que faz |
|---|---|
| `global.imageRegistry`, `global.imageTag`, `global.imagePullSecrets` | registry, tag padrão e pull secrets de todos os serviços |
| `global.environment`, `global.otel.endpoint` | `DEPLOYMENT_ENV` e `OTEL_EXPORTER_OTLP_ENDPOINT` |
| `global.installation`, `global.trustedProxies` | `KUMI_INSTALLATION` e `AUTH_TRUSTED_PROXIES` |
| `image.repository`, `image.tag`, `image.digest` | a imagem; a tag padrão é `global.imageTag`, depois o `appVersion` |
| `config` | variáveis num ConfigMap por componente; cada valor passa por `tpl` |
| `envFromSecrets` | Secrets lidos inteiros por `envFrom` |
| `database.host`, `.port`, `.name`, `.ca`, `.passwordSecret`, `.roles`, `.urls` | `urls` mapeia variável para role (`DATABASE_URL: app`) ou para `{role, format: dsn\|url, params}`; a URL não leva senha: a chave de cada usuário do `passwordSecret` é montada em `/etc/kumi/db/<usuário>`, e `KUMI_DB_PASSWORD_DIR` aponta para ela. Toda URL sai com `sslmode=verify-full`, sem opção: `ca` é o ConfigMap com a CA que assina o servidor, a interna ou a de um Postgres gerenciado (ADR 47) |
| `keys.provider`, `.secret`, `.rings`, `.ciphers` | `KEYS_PROVIDER`; no `local`, monta `<ring>.pem` em `<ring>/v1.pem` e `<cipher>` em `<cipher>/v1` |
| `license.enabled`, `.secret`, `.devTrustedKeys` | monta o `license.jwt` do Secret do pacote em `/etc/kumi/license` e define `LICENSE_FILE`; `devTrustedKeys` só para imagens `kumi_dev` |
| `tenancy.feed` | `TENANCY_FEED`; com `file`, monta o `tenants.json` do mesmo Secret (`license.secret`), no mesmo volume, e define `TENANCY_FEED_FILE` |
| `route.enabled`, `.parentRefs`, `.hostnames`, `.rules` | um HTTPRoute; cada regra é `{path, component, port}`. `parentRefs` aceita template: aponte `sectionName` para o listener de HTTPS, porque o de HTTP só redireciona |
| `global.hstsMaxAge` | segundos do `Strict-Transport-Security` das rotas; `0` ou ausente não o envia |
| `serviceAccount` | uma ServiceAccount sem token. Quem fala com quem fica no chart `kumi-network` (ADR 46) |

Por componente: `enabled`, `replicas`, `runMode`, `config`, `database.urls`, `ports`, `probes`, `service`, `autoscaling`, `pdb`, `resources`, `podSecurityContext`, `securityContext`, `strategy`, `extraVolumes`, `extraVolumeMounts`, `env`.

## Migrações

`migrations.enabled` cria um Job (hook `pre-install,pre-upgrade`, que o Argo CD roda como `PreSync`) com a imagem do serviço e `migrate up`, o `config` do chart, as montagens (`mounts`) e as URLs de `migrations.database.urls`.

Antes dele, `wait-for-postgres` espera o banco responder por até 60 tentativas, porque a política de rede só abre para um pod um instante depois que ele nasce (ADR 46). A imagem é a `postgres:18-alpine`; `migrations.waitImage` a troca por uma do registry do cliente. Um job que falha deixa os pods, e `kubectl logs` mostra a causa.

Toda mudança em `config` muda a anotação `checksum/config` e reinicia os pods.
