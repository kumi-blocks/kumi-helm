# kumi-postgres

Postgres para a Kumi no CloudNativePG. Precisa do operador instalado (chart `cnpg/cloudnative-pg`). Cria:

- o `Cluster` (`clusterName`, padrão o nome do release), com o banco de bootstrap (`owner.database`) e o dono (`owner.name`, superuser por padrão, para as migrações e os workers de partição e provisionamento);
- os roles de login das aplicações (`roles`), gerenciados pelo operador, sem `SUPERUSER` nem `BYPASSRLS`;
- um `Database` por item de `databases`, com `connect` dando `CONNECT` aos roles (o CloudNativePG tira o `CONNECT` do `PUBLIC`; o banco de bootstrap também pode ser listado só para isso);
- um Secret `kubernetes.io/basic-auth` por role (`<cluster>-<role>`), com a senha de `password`, a que já existe no Secret ou uma gerada. Com `existingSecret`, o chart usa esse Secret e não cria nada;
- com `expose.enabled`, o Service `<cluster>-external` no primário.

```yaml
clusterName: kumi-pg
imageName: ghcr.io/cloudnative-pg/postgresql:18.7-system-trixie
roles:
  - {name: kura_app}
  - {name: hashira_app}
databases:
  - {name: kumi, connect: [kura_app]}
  - {name: hashira, connect: [hashira_app]}
```

Os Services do operador são `<cluster>-rw` (primário), `<cluster>-ro` e `<cluster>-r`.

Fixe a imagem (`imageName`): sem ela o operador usa a versão padrão dele, e o webhook recusa voltar a versão maior depois.
