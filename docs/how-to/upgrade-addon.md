# Upgrade an add-on

Use this guide to change the chart version of an add-on. You have three options:

| Option | Scope | File |
|---|---|---|
| A. Change the version in the stack | All clusters that use the stack | `stacks/<stack>.yaml` |
| B. Make a new stack | Clusters that select the new stack | `stacks/v2.yaml` and `cluster.yaml` |
| C. Override the version for one cluster | One cluster | `envs/<env>/clusters/<cluster>/cluster.yaml` |

Before you start, read the release notes of the chart. Some new versions change the value keys.

## Option A: change the version in the stack

1. Open `stacks/<stack>.yaml`.
2. Change `version` of the add-on:

   ```yaml
     keda:
       chart: keda
       repoURL: https://kedacore.github.io/charts
       version: "2.21.1"
       namespace: keda
   ```

3. If the new version needs different values, change the value layers in the same pull request.
4. Run `make validate`.
5. Open a pull request. Examine the rendered diff for every cluster.

## Option B: make a new stack

Use a new stack to upgrade one cluster first and the other clusters later.

1. Copy `stacks/v1.yaml` to `stacks/v2.yaml`.
2. Change the versions in `stacks/v2.yaml`.
3. In `envs/<env>/clusters/<cluster>/cluster.yaml`, set the new stack:

   ```yaml
   stack: v2
   ```

4. In `tests/fixtures/clusters/<cluster>.yaml`, set `stack: v2` also. The render scripts read the stack from the fixture.
5. If `repoURL` changes, add the new URL to `sourceRepos` of the project `platform` in `bootstrap/projects.yaml`.
6. Run `make validate`.
7. When all clusters use `v2`, delete `stacks/v1.yaml` in a separate pull request.

## Option C: override the version for one cluster

1. Open `envs/<env>/clusters/<cluster>/cluster.yaml`.
2. Add `overrides.<addon>.version`:

   ```yaml
   stack: v1
   overrides:
     keda:
       version: "<version>"
   ```

3. Run `make validate`.
4. When the stack has the same version, remove the override.

The override changes only the version. The chart, `repoURL` and namespace come from the stack.

## Upgrade Argo CD

The add-on `argocd` follows the same options. Pay attention to these points:

1. Terraform installs the first Argo CD with the variable `argocd_chart_version` of the layer `40-platform`. After the first sync, the Application `<cluster>-argocd` owns the release.
2. Keep `argocd_chart_version` in the infra repository equal to the `argocd` version of the stack. A new cluster then starts with the same version.
3. `make test-appsets` installs Argo CD with the version from `stacks/v1.yaml`. Run the test after you change it.
4. The Application `<cluster>-argocd` does not prune. If the new chart removes a resource, delete the resource manually.

## Verify

1. After the merge, open the Application `<cluster>-<addon>`.
2. Make sure that `spec.sources[0].targetRevision` is the new version:

   ```sh
   kubectl -n argocd get application <cluster>-<addon> -o jsonpath='{.spec.sources[0].targetRevision}'
   ```

3. Make sure that the Application is `Synced` and `Healthy`.
