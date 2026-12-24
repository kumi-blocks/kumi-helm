# Kumi Helm

Charts Helm da Kumi: um por serviço e os de infra mínima de um ambiente. Serve a todos os módulos da Kumi (Kagi, Kanri, Kura, Mamori, Nagare, Kiroku e Mado) e à infra de que eles dependem. Quem instala é o Argo CD do ambiente, pelo `kumi-gitops`, que lê os charts deste repositório pelo caminho no git (sem registry de charts) e aplica os values de cada ambiente.

## Objetivo

- Descrever como cada serviço roda no Kubernetes, com um chart de biblioteca só (`kumi-common`) para todos.
- Subir a infra mínima de um ambiente de dev a partir de um cluster vazio: segredos, Postgres, Kafka, object storage, gateway e observabilidade.
- Servir ao BYOC sem mudança de chart: no cliente, os mesmos charts de serviço recebem Secrets e Postgres da nuvem dele (ADR 35 e ADR 36).

Os values de cada ambiente ficam no `kumi-gitops`, não aqui. Os values deste repositório são os padrões de cada chart.

| Chart | O que é |
|---|---|
| `kumi-common` | biblioteca: Deployments por `RUN_MODE`, Services, ConfigMaps, HTTPRoute, HPA/PDB e o Job de migração. Os charts de serviço só chamam `kumi.all` |
| `platform-kagi`, `platform-kanri`, `core-kura`, `core-mamori`, `platform-nagare`, `platform-kiroku`, `platform-mado` | um por serviço, cada um com um componente `server` em `RUN_MODE=all` |
| `kumi-network` | nega todo o tráfego do ambiente e abre só os fluxos da lista `flows` (ADR 46) |
| `kumi-ca` | a CA interna do ambiente, criada pelo cert-manager, e o ConfigMap `kumi-ca-bundle` com o que os pods confiam (ADR 47) |
| `kumi-secrets` | os Secrets do ambiente: gera no cluster o que falta (senhas, chaves EC P-256, chaves AES) e nunca muda o que existe (ADR 35) |
| `kumi-postgres` | um `Cluster` do CloudNativePG (ADR 36), com backup contínuo e restauração num instante (ADR 45) |
| `kumi-provision` | Jobs idempotentes: roles, bancos e schemas no Postgres, e os tópicos no Kafka (ADR 36) |
| `kumi-objectstore` | SeaweedFS num pod, S3 com object lock, SSE-S3 e lifecycle; cria os buckets e um usuário por serviço |
| `kumi-gateway` | GatewayClass, EnvoyProxy e o Gateway onde os HTTPRoute dos serviços se ligam. Com `tls.enabled`, a porta 80 só redireciona e responde ao desafio do certificado |
| `kumi-lgtm` | `grafana/otel-lgtm` num pod, o destino de observabilidade do dev (ADR 37), com os alertas do backup do Postgres (ADR 45) |
| `kumi-mailpit` | Mailpit num pod, o servidor de email de teste do dev e do local: recebe tudo o que o Kagi manda e não entrega nada |

## Configuração: como um serviço recebe o ambiente

Os values de um serviço só nomeiam Secrets; quem os preenche é o ambiente (`kumi-secrets` no dev, o gerenciador da nuvem do cliente no BYOC).

- `database`: host, banco, `passwordSecret` e os roles; `urls` monta cada variável de conexão (URL ou DSN) sem senha; a de cada usuário é um arquivo montado do `passwordSecret`, lido pelo serviço em `KUMI_DB_PASSWORD_DIR`.
- `keys`: o provedor do `kumi-keys` e, no `local`, o Secret com os anéis e as chaves de cifra, montado em `/etc/kumi/keys`.
- `license`: o Secret do pacote de licença, montado em `/etc/kumi/license`.
- `global.installation`: `saas` (a instalação que a Kumi opera) ou `byoc` (a de um cliente), passado a todos os serviços como `KUMI_INSTALLATION` (ADR 42). O Kagi e o Kanri não sobem sem ele: todo ambiente define o seu.
- `global.trustedProxies`: os CIDRs dos proxies na frente dos serviços, passados a todos como `AUTH_TRUSTED_PROXIES`. A trilha registra o IP do `X-Forwarded-For` só além deles.
- `tenancy`: `kafka` (SaaS, com o Kanri) ou `file` (BYOC, com o `tenants.json` do mesmo Secret da licença).
- `envFromSecrets`: Secrets lidos inteiros por `envFrom`.
- `route`: um HTTPRoute no Gateway, com os hostnames e os caminhos.
- `config`: variáveis do serviço; aceitam template (`{{ .Values.global.domain }}`).

### Chave do Kanri no Kagi

O Kagi só aceita `PUT /v1/tenants/{tenant_id}` do app do Kanri, `<tenant da plataforma>.kanri`. O Kanri prova quem é com a própria chave, sem segredo partilhado (ADR 42, seção 3):

- `platform-kanri`: o anel `kanri-client` do bloco `keys` assina. No `local`, é a chave `kanri-client.pem` (EC P-256) do Secret `kanri-keys`. O ambiente define `KAGI_CLIENT_ID: <tenant da plataforma>.kanri`;
- `platform-kagi`: o ambiente define `KAGI_SERVICES: kanri=http://<serviço do Kanri>.<namespace>.svc.cluster.local:8080/.well-known/jwks.json`, de onde o Kagi lê a parte pública. Também vale um `https`.

O JWKS só responde dentro do cluster: a rota pública do Kanri leva apenas `/kanri`.

Nenhum dos dois precisa do outro para subir. Num ambiente que já existe, atualize o Kagi antes do Kanri: até lá, os tenants novos ficam em `provisioning` e o Kanri tenta de novo sozinho.

**Troca da chave.** Só o Kanri muda. Com o Vault, crie uma versão nova do anel: ela sai no JWKS na hora e assina 5 minutos depois. No `local`, troque o valor de `kanri-client.pem` e reinicie o Kanri: ele tenta de novo até o Kagi ler a chave nova, em cerca de um minuto.

Uma instalação sem o Kanri (BYOC) não define `KAGI_SERVICES`: o app não existe, e com `global.installation: byoc` a rota também não.

### Emails do console

O Kagi manda por email o link de recuperação de senha e o convite do primeiro admin de um cliente (ADR 42). O ambiente escolhe o remetente no `config` do `platform-kagi`:

- `KAGI_PASSWORD_RESET_EMAIL: env`: o servidor SMTP de `KAGI_PASSWORD_RESET_SMTP_HOST`, `KAGI_PASSWORD_RESET_SMTP_PORT` e `KAGI_PASSWORD_RESET_FROM_ADDRESS`, com usuário e senha num Secret de `envFromSecrets`. É o único que vale com `global.installation: saas`;
- `KAGI_PASSWORD_RESET_EMAIL: platform`: o provedor que o cliente configura no tenant da plataforma, no BYOC;
- `off`, o padrão: não há recuperação de senha, e o Kagi recusa o convite com um erro que diz isso.

## BYOC: licença e extensões

O cliente instala o Kagi, o Mado e os produtos que contratou (Kura, Mamori ou os dois), sem o Kanri. O Nagare e o Kiroku são extensões: vêm com qualquer produto, e a chave é instalar ou não o chart (ADR 41). Nenhum chart depende do outro.

**Pacote de licença.** O zip que o Kanri entrega tem `license.jwt` e `tenants.json`, e a licença leva o hash dos bytes exatos do `tenants.json` (ADR 39). Os dois vão num Secret só, trocado num `apply` só:

```sh
kubectl create secret generic kumi-license -n kumi --from-file=license.jwt --from-file=tenants.json --dry-run=client -o yaml | kubectl apply -f -
```

O chart monta os dois num volume só, sem `subPath`, e o kubelet troca o volume inteiro de uma vez. Não edite nem reformate o `tenants.json`: um par que não bate mantém o último registro bom nos pods que já rodam, mas impede um pod novo de subir. Com `tenancy.feed: kafka`, a licença não pode ter esse hash.

**Values.** `global.installation: byoc` em todos os charts. `tenancy.feed: file` no Kura, no Mamori, no Nagare, no Kiroku e no Mado. O Mado leva também `MADO_CONTRACT_SOURCE: file` e fica sem `MADO_UPSTREAM_KANRI_URL`. `global.trustedProxies` leva a rede do gateway do cliente e a dos pods do Mado. `AUTH_DPOP_ORIGINS` no `config` de cada serviço leva as origens por onde ele é chamado: a pública e a do seu `MADO_UPSTREAM_<SERVIÇO>_URL`, quando o Mado usa um endereço interno. Se faltar a segunda, o console não fala com o serviço.

**Rede.** Instale o `kumi-network` antes dos outros, num cluster cujo CNI aplica `NetworkPolicy`; um que não aplica aceita a política e a ignora. Com o Helm puro, os namespaces da lista `namespaces` precisam existir antes: crie-os com `kubectl create namespace` ou tire da lista o que não usa. `createNamespaces: true` é para o Argo CD: o Helm recusa um namespace que já existe. Com Postgres, Kafka ou object storage gerenciados, troque o seletor do destino pelos endereços dele, e some à exclusão de `internet` os endereços públicos da sua própria rede. Num cluster com NodeLocal DNSCache, o pod consulta um endereço link-local, e não o pod do CoreDNS: troque o destino `dns` por ele, ou nenhum nome resolve. Uma integração nova é uma linha em `flows`:

```yaml
peers:
  postgres: {selector: null, cidrs: [10.20.0.0/24]}
  dns: {selector: null, cidrs: [169.254.20.10/32]}  # só com NodeLocal DNSCache; o endereço é o do seu cluster
flows:
  smtp: {from: [kagi], to: [internet], ports: [587]}
```

**CA interna e Postgres.** Todo serviço confere o certificado do Postgres (`sslmode=verify-full`, ADR 47), então o ConfigMap `kumi-ca-bundle` precisa existir no namespace antes do primeiro serviço. Há dois caminhos:

- instale o `kumi-ca` no namespace do cert-manager, antes dos outros. Ele cria a CA e o ConfigMap, e o `kumi-postgres` pede a ela o certificado do servidor. Com o Helm puro, os namespaces de `bundle.namespaces` precisam existir antes;
- ou use o seu emissor: crie o ConfigMap com a sua CA, em `ca.crt`, e aponte o `tls.issuerRef` do `kumi-postgres` para ele.

Num Postgres gerenciado, ponha em `database.ca` um ConfigMap com a CA da nuvem (na AWS, o [bundle do RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/UsingWithRDS.SSL.html)) e ligue no servidor a recusa de conexão sem TLS (`rds.force_ssl=1`). Trocar a CA interna não tem parada, em três passos: some a versão nova em `versions` e reinicie os pods; torne-a `active` e renove os certificados; tire a antiga e reinicie de novo.

**Tópicos do Kagi.** Os tópicos `kagi.access.v1` e `kagi.key.v1` precisam existir no Kafka de `KAFKA_BROKERS` antes dos serviços, com `cleanup.policy: delete` e retenção acima de `20m`. O `kumi-provision` os cria quando estão em `kafka.topics`; sem ele, crie os dois antes do primeiro `helm install`. A API do Kagi, do Kura, do Mamori, do Kanri, do Nagare e do Kiroku só fica pronta depois de ler o `kagi.access.v1`. Um tópico vazio basta, e nenhum passo da criação dele depende do Kagi: sem o tópico ou sem o broker, o pod fica `0/1`, a verificação do `/readyz` cita o tópico e o log repete um aviso com o erro do broker. `AUTH_REVOCATION_BROKERS` e `AUTH_REVOCATION_TOPIC` no `config` do serviço apontam para outro lugar.

| Sem | O que muda no resto |
|---|---|
| Nagare | `MADO_UPSTREAM_NAGARE_URL` vazia. O banco e os tópicos do Nagare saem do `kumi-provision` |
| Kiroku | `AUDIT_ACCESS_READS: "off"` em todos os serviços e `MADO_UPSTREAM_KIROKU_URL` vazia. Com `kiroku`, o `/readyz` de cada serviço espera o tópico `kiroku.settings.v1`, que pode não existir. O banco, os buckets e os tópicos do Kiroku saem da provisão |

Escreva `"off"` com aspas: sem elas o YAML lê `false`, e o serviço recusa o valor. O HTTPRoute de cada serviço vem no chart dele, então não sobra rota de uma extensão que não foi instalada. Exemplos em `charts/<chart>/ci/byoc-values.yaml`.

**Postgres.** Gerenciado, com o backup da nuvem, ou o chart `kumi-postgres` com `instances: 3` e `backup.enabled: true`. Os requisitos de cada um estão no ADR 45, e o roteiro de restauração, em [`docs/restauracao.md` do `kumi-gitops`](https://github.com/kumi-blocks/kumi-gitops/blob/develop/docs/restauracao.md).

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
| `make lint` | `helm lint --strict` de cada chart, com cada `ci/*-values.yaml` dele |
| `make render` | `helm template` de cada chart de aplicação, como o Argo CD faz |
| `make test` | confere as variáveis e o volume do pacote de licença com `kafka` e com `file`, e a `KUMI_INSTALLATION` e a `AUTH_TRUSTED_PROXIES` de cada serviço, e que nenhuma conexão com o Postgres deixa de conferir o servidor. Precisa de `jq` e `yq` |
| `make check` | `lint`, `render` e `test` |

O CI (`.github/workflows/ci.yml`) roda `make check` em todo PR e push na `develop`, com o Helm 4.

## ADRs

- [07: Isolamento dos dados por tenant](https://github.com/kumi-blocks/architecture/blob/develop/adr/07-dados-isolamento-por-tenant.md)
- [22: Chave de assinatura da licença e pacote do BYOC](https://github.com/kumi-blocks/architecture/blob/develop/adr/22-chave-da-licenca-e-pacote-do-byoc.md)
- [33: `kumi-storage`, object storage unificado](https://github.com/kumi-blocks/architecture/blob/develop/adr/33-kumi-storage-object-storage-unificado.md)
- [35: Segredos do ambiente](https://github.com/kumi-blocks/architecture/blob/develop/adr/35-segredos-do-ambiente.md)
- [36: Postgres do ambiente](https://github.com/kumi-blocks/architecture/blob/develop/adr/36-postgres-do-ambiente.md)
- [37: Observabilidade do ambiente](https://github.com/kumi-blocks/architecture/blob/develop/adr/37-observabilidade-do-ambiente.md)
- [39: Licença emitida e guardada pelo Kanri](https://github.com/kumi-blocks/architecture/blob/develop/adr/39-licenca-emitida-e-guardada-pelo-kanri.md)
- [41: Nagare e Kiroku são extensões](https://github.com/kumi-blocks/architecture/blob/develop/adr/41-nagare-e-kiroku-sao-extensoes.md)
- [42: Um padrão único de acesso](https://github.com/kumi-blocks/architecture/blob/develop/adr/42-padrao-unico-de-acesso.md)
- [45: Backup e restauração do Postgres](https://github.com/kumi-blocks/architecture/blob/develop/adr/45-backup-e-restauracao-do-postgres.md)
- [46: Política de rede](https://github.com/kumi-blocks/architecture/blob/develop/adr/46-politica-de-rede.md)
- [47: Cifra em trânsito e no disco](https://github.com/kumi-blocks/architecture/blob/develop/adr/47-cifra-em-transito-e-disco.md)
