# dev-issuer

O emissor de tokens de dev (`tools/dev-issuer` no workspace), só para o ambiente de dev. Usa o [kumi-common](../../../../charts/kumi-common/README.md) e fica fora de `charts/`, então não é publicado no GHCR.

- Deployment e Service `dev-issuer`, porta 8085: `/.well-known/jwks.json` e `/oauth2/token`.
- `DEV_ISSUER_TENANTS` define quais tenants têm chave no JWKS. Um token do `make token` para um tenant fora da lista é recusado.
- `components.api.expose.enabled` publica a porta 8085 no nó.
