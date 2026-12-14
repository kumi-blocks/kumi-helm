# kumi-common

Chart de biblioteca dos blocos da Kumi. Não instala nada sozinho: cada bloco depende dele (`file://../kumi-common`) e tem um template de uma linha por recurso:

```yaml
{{ include "kumi.deployments" . }}
```

Templates: `kumi.serviceAccount`, `kumi.configs`, `kumi.deployments`, `kumi.services`, `kumi.autoscaling` (HPA e PDB), `kumi.networkPolicies`, `kumi.topicsJob` e `kumi.migrationsJob`.

## Modelo

Um bloco é um binário com vários componentes. Cada entrada de `components` vira um Deployment `<chart>-<componente>` (ou `fullnameOverride`), com `RUN_MODE` igual a `runMode` (`api`, padrão, ou `worker`). Assim se chega aos nomes `[bloco]-[nome]-[serviço]-[api|worker]`.

`componentDefaults` é mesclado em todos os componentes; o componente vence.

## Valores (os mesmos em todo bloco)

| Chave | O que faz |
|---|---|
| `global.imageRegistry`, `global.imagePullSecrets` | registry e pull secrets para todos os charts |
| `global.environment` | vira `DEPLOYMENT_ENV` |
| `global.otel.endpoint` | vira `OTEL_EXPORTER_OTLP_ENDPOINT` |
| `image.repository`, `image.tag`, `image.digest` | imagem do bloco; a tag padrão é o `appVersion` |
| `config` | variáveis do bloco, num ConfigMap por componente (`envFrom`) |
| `secretEnv` | variáveis sensíveis, num Secret por componente |
| `existingSecret` | um Secret já existente, lido por `envFrom` (External Secrets, Sealed Secrets) |
| `files` | arquivos num ConfigMap montado em `/config` (`filesMountPath`) |
| `networkPolicy.enabled`, `.from`, `.probeCIDRs` | NetworkPolicy de entrada: o mesmo release, os `from` e as portas expostas; `probeCIDRs` libera a porta admin para kubelets fora da rede de pods |
| `serviceAccount.create`, `.annotations` | uma ServiceAccount por release, sem token montado |

Por componente (`components.<nome>`, também em `componentDefaults`):

| Chave | O que faz |
|---|---|
| `enabled`, `replicas`, `runMode` | |
| `config`, `secretEnv`, `existingSecret`, `files` | somados aos do bloco; o componente vence |
| `inheritConfig: false` | não recebe `config`, `secretEnv`, `existingSecret` nem `files` do bloco (o Envoy) |
| `image` | mesclado sobre a imagem do bloco (mesma tag, outro repositório) |
| `ports`, `probes` | padrão: `http` 8080 (só api) e `admin` 8081; startup e liveness em `/healthz`, readiness em `/readyz`, na admin |
| `service` | ClusterIP com o nome do componente; desligado para workers |
| `expose` | um segundo Service `<nome>-external` (`LoadBalancer` ou `NodePort`); desligado por padrão |
| `autoscaling`, `pdb` | HPA (CPU/memória) e PodDisruptionBudget |
| `networkPolicy.from`, `.allowAll` | quem mais pode chegar neste componente |
| `resources`, `nodeSelector`, `affinity`, `tolerations`, `topologySpreadConstraints`, `priorityClassName` | |
| `podSecurityContext`, `securityContext` | padrão: não root (65532), raiz só leitura, sem capabilities, seccomp `RuntimeDefault`; `/tmp` é um `emptyDir` |
| `extraVolumes`, `extraVolumeMounts`, `env` | |

## Jobs

Os dois rodam como hooks `pre-install,pre-upgrade`, antes dos Deployments:

- `topics` (peso -10): `rpk topic create --if-not-exists` para `topics.names`, com `topics.brokers` ou o `KAFKA_BROKERS` do bloco.
- `migrations` (peso 0): a imagem do bloco com `migrate up` (`args`), com o `config` do bloco mais `migrations.config`/`secretEnv`/`existingSecret`. A URL do dono do banco vai em `migrations.secretEnv` ou num Secret.

Os hooks usam a ServiceAccount padrão do namespace, porque a do release ainda não existe no pre-install.

Toda mudança em `config`, `secretEnv` ou `files` muda a anotação `checksum/config` e reinicia os pods.
