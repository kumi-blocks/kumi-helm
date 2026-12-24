# This file

Only commands, conventions and traps that the code does not show. What a component does, and why, goes in the README or
in an ADR, never here. A new line here must name something an agent would get wrong without it.

# Commands

- `make check`: what CI runs. `helm lint --strict` plus `helm template` of every chart with each of its `ci/*-values.yaml`, then `make test`, which asserts the license package mount, `KUMI_INSTALLATION`, `AUTH_TRUSTED_PROXIES` and the TLS of Postgres (needs `jq` and `yq`).
- `make deps`: rebuilds `charts/<chart>/charts/` from `kumi-common`. Run it after any change to `charts/kumi-common`, or lint and render use the old copy.
- One chart: `helm template demo charts/<chart> -f charts/<chart>/ci/ci-values.yaml`.

# Conventions

- A service chart holds one template, `templates/kumi.yaml` with `{{ include "kumi.all" . }}`. New Kubernetes objects for services go in `charts/kumi-common/templates`, never in a service chart.
- Each service chart depends on `kumi-common` by `file://../kumi-common`. When you bump the `kumi-common` version, update the dependency in every service `Chart.yaml` and refresh its `Chart.lock` with `helm dependency update`.
- Every chart but `kumi-lgtm` has a `ci/ci-values.yaml`; `make check` checks that one on its defaults. A new chart should get one.
- Values name Secrets, never hold secret values. The environment fills them: `kumi-secrets` in dev, the customer's cloud in BYOC (ADR 35).
- `kumi-secrets` generates a Secret only when it is missing and never rewrites a generated one. `kumi-provision` runs idempotent SQL and topic creation. Keep both safe to rerun on every sync.
- Docs and READMEs are in Portuguese.

# Gotchas

- A connection that no line of `flows` in `charts/kumi-network/values.yaml` opens is refused or hangs (ADR 46). Add the line with the feature that needs it. The ports are the ones of the pods, not of the Services.
- The network policy opens to a pod a moment after it starts. A Job waits for its target in a loop before it works. Do not use `restartPolicy: OnFailure` for that: the pod and its logs are gone when the Job gives up.
- `license.jwt` and `tenants.json` are a pair (ADR 39): one Secret, one volume, no `subPath`.
- Argo CD reads these charts from git at the `helmRevision` of the environment (`develop` in dev). A change reaches dev only after it merges. The local k3d environment in `kumi-gitops` reads a snapshot of the working tree instead.
- Argo CD renders with `helm template`, so `lookup` returns nothing. Do not use it to keep state between syncs.
- `charts/*/charts/` and `*.tgz` are gitignored. The `Chart.lock` files are committed.

# Boundaries

- Environment values (domain, image tags, sizes, the dev license) live in `kumi-gitops`, not here.
- Charts serve dev and BYOC alike. Do not add a chart that only one customer needs.
