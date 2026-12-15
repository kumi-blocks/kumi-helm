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
```

- **Publicação na `develop`:** em todo push na `develop`, depois do `ci-ok`, o job `publish` publica com o `GITHUB_TOKEN` cada chart que mudou no push, como `<version do Chart.yaml>-dev.<sha7>`. Exemplo: `0.1.1-dev.9cc1d44`. Uma mudança no `kumi-common` publica também os charts que dependem dele.
- **Release (ADR-0028):**
  - Abra um PR da `develop` para a `main` com o título `Release X.Y.Z`.
  - No merge, a esteira publica na versão `X.Y.Z` cada chart que mudou desde a última release, cria as tags `vX.Y.Z` e `<chart>/vX.Y.Z` e a release do GitHub com a lista dos charts.
  - Ninguém sobe `version` à mão: o `version` do `Chart.yaml` é só a base das versões de dev, e a esteira injeta a versão da release no `helm package`. Versão já publicada não é sobrescrita.
  - O `appVersion` é a versão do serviço.
- `values.schema.json`: os quatro blocos compartilham um schema, gerado por `scripts/gen-schema.py` (`make schema`). Não edite o JSON à mão; o CI roda `--check`. O `kumi-postgres` tem o seu.
- Testes: `charts/*/tests` (helm-unittest). Depois de mexer no `kumi-common`, rode `make deps` (os blocos levam uma cópia dele em `charts/`).
- CI: `.github/workflows/ci.yml` chama o `helm-ci.yml` do `kumi-tools` (mesmas versões de helm, helm-unittest e ct) e confere o schema.
- Instalar do GHCR: `helm install core-kura oci://ghcr.io/kumi-labs/charts/core-kura --version 0.1.0 -f meus-valores.yaml`.

## Ambientes

Nenhum ambiente é instalado daqui. O `kumi-labs/kumi-gitops` declara, por ambiente, a versão de cada chart, os valores e a tag da imagem; o Argo CD do cluster aplica. O ambiente de dev (portas, acesso do Mac, segredos, imagens) está descrito no README daquele repositório.

Para uma mudança de chart chegar a um ambiente:
1. Faça merge na `develop`. O job `publish` publica `<version>-dev.<sha7>`, e o link aparece no resumo do run.
2. No dev, mude por PR o `targetRevision` do Application no `kumi-gitops` para essa versão.
3. Para a release, a versão estável sai do PR `Release X.Y.Z`.
