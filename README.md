# kumi-helm

Charts Helm dos blocos da Kumi, publicados em `oci://ghcr.io/kumi-labs/charts`. A decisão está no ADR-0015, no workspace (`docs/adr/0015-kubernetes-helm-e-ambientes.md`). Os ambientes (valores, versões e o Argo CD que os aplica) ficam no `kumi-labs/kumi-gitops`.

## Layout

| Caminho | O que é |
|---|---|
| `charts/kumi-common` | chart de biblioteca: Deployments por `RUN_MODE`, Services, ConfigMap/Secret, HPA/PDB, NetworkPolicy e os jobs de tópicos e migração. Os blocos só chamam os templates dele |
| `charts/core-kura` | Kura: `core-kura-ledger-api`, `core-kura-query-api` e os workers `outbox`, `projector`, `partitions` e `provisioner` |
| `charts/platform-hashira` | Hashira: `platform-hashira-tenants-api` e os workers `outbox` e `provisioner` |
| `charts/platform-kagi` | Kagi: `platform-kagi-auth-api` e `platform-kagi-worker` |
| `charts/edge-torii` | borda: `edge-envoy`, `edge-torii-authz-api` e `edge-torii-ratelimit-api` |
| `charts/kumi-postgres` | Postgres no CloudNativePG: cluster, roles, bancos e o Service externo |
| `scripts/` | `gen-schema.py` (gera os `values.schema.json`) |

O nome de cada Deployment segue `[bloco]-[nome]-[serviço]-[api|worker]`: o chart se chama `<bloco>-<nome>` e cada componente em `components` vira `<chart>-<componente>`, com o `RUN_MODE` e a configuração dele.

## Charts

```sh
make check     # schema gerado, helm lint --strict, ct lint e helm unittest
make package   # .dist/*.tgz
make publish   # publica em oci://ghcr.io/kumi-labs/charts as versões que ainda não estão lá
```

- Publicação: o job `publish` do CI roda `make publish` em todo push na `develop`, depois do `ci-ok`, com o `GITHUB_TOKEN`. Versão já publicada não é sobrescrita: para publicar mudança, suba a `version`. Localmente, `make login` antes.

- Versão: `version` no `Chart.yaml` de cada chart (SemVer). Mudou template ou valor padrão, sobe a versão; o `appVersion` é a versão do serviço.
- `values.schema.json`: os quatro blocos compartilham um schema, gerado por `scripts/gen-schema.py` (`make schema`). Não edite o JSON à mão; o CI roda `--check`. O `kumi-postgres` tem o seu.
- Testes: `charts/*/tests` (helm-unittest). Depois de mexer no `kumi-common`, rode `make deps` (os blocos levam uma cópia dele em `charts/`).
- CI: `.github/workflows/ci.yml` chama o `helm-ci.yml` do `kumi-tools` (mesmas versões de helm, helm-unittest e ct) e confere o schema.
- Instalar do GHCR: `helm install core-kura oci://ghcr.io/kumi-labs/charts/core-kura --version 0.1.0 -f meus-valores.yaml`.

## Ambientes

Nenhum ambiente é instalado daqui. O `kumi-labs/kumi-gitops` declara, por ambiente, a versão de cada chart, os valores e a tag da imagem; o Argo CD do cluster aplica. O ambiente de dev (portas, acesso do Mac, segredos, imagens) está descrito no README daquele repositório.

Para uma mudança de chart chegar a um ambiente: suba a `version` do chart, faça merge na `develop` (o CI confere e o job `publish` publica a versão nova no GHCR) e mude, por PR, o `targetRevision` do Application no `kumi-gitops`.
