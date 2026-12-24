# kumi-postgres

Postgres para a Kumi no CloudNativePG: um `Cluster` com o superusuário num Secret que já existe (`superuserSecret`, tipo `kubernetes.io/basic-auth`, usuário `postgres`). Precisa do operador instalado (chart `cnpg/cloudnative-pg`).

Roles, bancos e schemas não ficam aqui: o `kumi-provision` cria tudo com SQL idempotente, do mesmo jeito contra este cluster ou contra um Postgres gerenciado (ADR 36). Os clientes conectam em `<clusterName>-rw:5432`.

## Backup

Com `backup.enabled`, cada segmento do WAL vai para o bucket ao menos uma vez por minuto (`archive_timeout`), e uma cópia base sai por dia. Precisa do plugin `plugin-barman-cloud` no namespace do operador e do cert-manager.

O chart não apaga cópia nenhuma: a credencial do banco não deve poder fazer isso (ADR 45). O bucket precisa de:

- versionamento e object lock, com retenção padrão de 30 dias em modo `COMPLIANCE`;
- ciclo de vida que expira o objeto com 32 dias e a versão antiga um dia depois;
- cifra em repouso. Com `backup.encryption: aws:kms`, a chave é a padrão do bucket;
- uma permissão que só escreve, lê e lista. Sem `credentialsSecret`, vale a identidade do service account (`serviceAccountAnnotations`).

O primeiro backup sai quando o cluster nasce, e **um backup que falhou não é repetido até o dia seguinte**: o bucket precisa existir antes. O `Service` `<release>-metrics` expõe a idade da última cópia e a fila do arquivamento.

## Restauração

Uma restauração cria outro cluster; não volta o atual no lugar. Troque o `clusterName` por um nome que nunca arquivou no bucket e diga de onde ler:

```yaml
clusterName: kumi-pg-r1
recovery:
  source: kumi-pg
  targetTime: "2026-12-24T14:05:00Z"  # vazio: o fim do arquivo
```

O `Cluster` anterior continua no ar, porque o Argo CD não o apaga (`Prune=false,Delete=false`). O bloco `recovery` pode sair depois que o cluster novo está de pé. O roteiro inteiro, com os eventos e a troca dos serviços, está em [`docs/restauracao.md` do `kumi-gitops`](https://github.com/kumi-blocks/kumi-gitops/blob/develop/docs/restauracao.md).
