# Commands

Run all commands from the repository root.

## Make targets

| Target | Variables | Description |
|---|---|---|
| `make validate` | `RENDERED` | Runs `make render`, checks the dashboards, runs `kubeconform` on `bootstrap/` and on the rendered manifests, checks the stack versions and forbids `kind: Secret`. |
| `make render` | `RENDERED` (default `.tmp/rendered`) | Deletes `$(RENDERED)` and renders every add-on and application of every cluster into `$(RENDERED)/<env>/<cluster>/`. If a render fails, it deletes `$(RENDERED)`. |
| `make test-rules` | `RULES` (default `.tmp/rules`) | Extracts `spec` of every `addons/*/manifests/prometheusrule-*.yaml`, then runs `promtool check rules` and `promtool test rules` with `tests/rules/*.test.yaml`. Needs `yq` and Docker. |
| `make test-appsets` | `KEEP_CLUSTER=1` keeps the kind cluster | Runs `tests/appset/run.sh`. |

## Scripts

### `scripts/render-addon.sh`

```sh
scripts/render-addon.sh <env> <cluster> <addon>
```

Renders one add-on to standard output.

- Reads the stack and the cluster Secret values from `tests/fixtures/clusters/<cluster>.yaml`.
- Uses `overrides.<addon>.version` from `envs/<env>/clusters/<cluster>/cluster.yaml`, if it is set.
- Applies the value layers 1 to 3 and the `valuesObject`.
- Adds `kustomize build` of `additionalResources.path`, if it is set.
- Needs `helm`, `yq` and `kustomize`.

### `scripts/render-app.sh`

```sh
scripts/render-app.sh <env> <cluster> <app>
```

Renders one application to standard output.

- Reads `envs/<env>/apps/<app>/release.yaml` and `tests/fixtures/clusters/<cluster>.yaml`.
- Gets the chart `app` from the tag `v<chartVersion>` of `https://github.com/vikbaranov/demo-helm-charts.git`.
- Renders a digest that starts with `TODO_` as `sha256:` and 64 zeros.
- Needs `helm`, `yq` and `git`.

| Variable | Description |
|---|---|
| `CHARTS_DIR` | A local checkout of `demo-helm-charts`. If it is set, the script does not fetch the chart. The chart version must be equal to `chartVersion`. |
| `CHARTS_REF` | The branch, tag or commit to fetch. The default is `v<chartVersion>`. |

Example:

```sh
CHARTS_DIR=../demo-helm-charts scripts/render-app.sh dev dev-shared backend
```

### `scripts/render-all.sh`

```sh
scripts/render-all.sh <out>
```

Renders every add-on and application of every cluster into `<out>/<env>/<cluster>/<name>.yaml`. For each folder `envs/<env>/clusters/<cluster>/`, it renders each folder in `envs/<env>/addons/` and `envs/<env>/apps/`.

### `tests/appset/run.sh`

```sh
tests/appset/run.sh
```

Runs the kind test of `bootstrap/`. See [Validate changes](../how-to/validate-changes.md#test-the-applicationsets-on-kind).

| Variable | Description |
|---|---|
| `KEEP_CLUSTER=1` | Keeps the kind cluster `gitops-test` and prints the `KUBECONFIG` path. |

Needs `kind`, `helm`, `kubectl`, `yq`, `jq`, `rsync`, `git` and `kubeconform`.
