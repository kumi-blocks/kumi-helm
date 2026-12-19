# kumi-postgres

Postgres para a Kumi no CloudNativePG: um `Cluster` com o superusuário num Secret que já existe (`superuserSecret`, tipo `kubernetes.io/basic-auth`, usuário `postgres`). Precisa do operador instalado (chart `cnpg/cloudnative-pg`).

Roles, bancos e schemas não ficam aqui: o `kumi-provision` cria tudo com SQL idempotente, do mesmo jeito contra este cluster ou contra um Postgres gerenciado (ADR 36). Os clientes conectam em `<clusterName>-rw:5432`.
