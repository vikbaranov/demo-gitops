# Add an add-on

Use this guide to add a cluster add-on. In this guide, `<addon>` is the add-on name, for example `keda`. The add-on name is the key in the stack and the folder name in `addons/` and `envs/<env>/addons/`.

## 1. Add the add-on to the stack

1. Add an entry to `stacks/<stack>.yaml`:

   ```yaml
     keda:
       chart: keda
       repoURL: https://kedacore.github.io/charts
       version: "2.21.1"
       namespace: keda
   ```

2. If the chart is in an OCI registry, write `repoURL` without `oci://`. For example, `public.ecr.aws/karpenter`.
3. Set `version` to a fixed version. `make validate` fails if `version` is empty.
4. Add the add-on to every stack that a cluster of the environment uses. If you do not, the ApplicationSet `addons` fails.

## 2. Allow the add-on in the project

The project `platform` limits the chart repositories and the namespaces.

1. If `repoURL` is new, add it to `sourceRepos` of the project `platform` in `bootstrap/projects.yaml`.
2. If `namespace` is new, add it to `destinations` of the project `platform`.

If you do not do this, the Application gets the condition `InvalidSpecError`.

## 3. Add the common values

1. Create `addons/<addon>/values.yaml`.
2. Put the values for all environments in this file.
3. If the add-on needs AWS access, set the service account name. The Pod Identity association uses this name.

## 4. Enable the add-on in the environment

1. Create `envs/<env>/addons/<addon>/values.yaml`.
2. If you have no values for the environment, write `{}`. The folder must exist. Git does not keep an empty folder.

## 5. Pass cluster metadata (optional)

If the add-on needs the cluster name or a value of the cluster Secret, add it to `valuesObject`.

1. Add a branch to `templatePatch` in `bootstrap/appset-addons.yaml`:

   ```yaml
       {{- else if eq $a "fluent-bit" }}
       {{- $vals = dict "clusterName" .name "region" .metadata.labels.region }}
   ```

2. Add the same values to the function `values_object` in `scripts/render-addon.sh`:

   ```sh
         "fluent-bit": {"clusterName": $n, "region": $region},
   ```

3. If the add-on needs a new annotation of the cluster Secret, add it in the infra repository, layer `40-platform`. Add it also to every file in `tests/fixtures/clusters/`.

The two files must match. If they do not match, `make validate` renders values that Argo CD does not use.

## 6. Add extra manifests (optional)

If the add-on needs manifests that the chart does not have, use `additionalResources`.

1. Create a kustomization, for example `addons/<addon>/manifests/kustomization.yaml`.
2. Set `namespace` in the kustomization.
3. Add the path to the stack entry:

   ```yaml
       additionalResources:
         path: addons/kube-prometheus-stack/manifests
   ```

Argo CD applies the kustomization in the same Application as the chart. Do not put a `kind: Secret` in Git. `make validate` fails on it. Use an ExternalSecret.

## 7. Give the add-on IAM access (optional)

The add-ons get AWS access through EKS Pod Identity. The infra repository `vikbaranov/demo-infra` creates the roles and the associations in `stacks/40-platform/pod_identity.tf`.

1. Add a role and an association for the namespace and the service account of the add-on.
2. Apply the layer `40-platform`.

## 8. Update the kind test

`tests/appset/run.sh` lists all expected Applications in `EXPECTED_APPS`. The test uses the real `envs/dev/addons/`.

1. If you enable the add-on in `envs/dev`, add `dev-shared-<addon>` to `EXPECTED_APPS`.
2. Run `make test-appsets`.

## 9. Validate

1. Run `make validate`.
2. Open a pull request. Examine the rendered diff in the job summary.

See [Validate changes](validate-changes.md).

## Result

The ApplicationSet `addons` makes the Application `<cluster>-<addon>` for each cluster of the environment.
