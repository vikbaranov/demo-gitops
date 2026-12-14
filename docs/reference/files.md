# Files

## `envs/<env>/clusters/<cluster>/cluster.yaml`

| Key | Required | Description |
|---|---|---|
| `stack` | Yes | The stack name. It selects `stacks/<stack>.yaml`. |
| `overrides.<addon>.version` | No | The chart version of the add-on for this cluster. It replaces the stack version. |

```yaml
stack: v1
overrides:
  keda:
    version: "9.9.9-test"
```

The folder name `<cluster>` must be equal to the `name` of the cluster Secret.

## `envs/<env>/apps/<app>/release.yaml`

| Key | Required | Written by | Used as |
|---|---|---|---|
| `chartVersion` | Yes | A person, in a pull request | `targetRevision` of the chart `app` |
| `image.digest` | Yes | The release workflow of the application | parameter `image.digest` |
| `migrations.digest` | No | The release workflow of the application | parameter `migrations.image.digest` |

```yaml
chartVersion: "0.3.1"
image:
  digest: "sha256:3095c85d6e2a26a23380dbd0dc887657e94f40c7746f16746000b65b8085a689"
migrations:
  digest: "sha256:7c484a26e6131ce805f89bc5ed0c4b03837364037f44e8c178e95e8642ce9295"
```

## `stacks/<stack>.yaml`

The file has one key `addons`. Each key under `addons` is an add-on name.

| Key | Required | Description |
|---|---|---|
| `addons.<addon>.chart` | Yes | The chart name. |
| `addons.<addon>.repoURL` | Yes | The Helm repository URL. For an OCI registry, the URL has no `oci://`. |
| `addons.<addon>.version` | Yes | The chart version. `make validate` fails if it is empty. |
| `addons.<addon>.namespace` | Yes | The destination namespace. |
| `addons.<addon>.additionalResources.path` | No | The path of a kustomization. Argo CD applies it in the same Application. |

```yaml
  kube-prometheus-stack:
    chart: kube-prometheus-stack
    repoURL: https://prometheus-community.github.io/helm-charts
    version: "96.2.1"
    namespace: monitoring
    additionalResources:
      path: addons/kube-prometheus-stack/manifests
```

## The cluster Secret

Terraform creates the cluster Secret in the namespace `argocd`. The code is in the infra repository `vikbaranov/demo-infra`, layer `stacks/40-platform`.

| Kind | Key | Read by |
|---|---|---|
| Label | `argocd.argoproj.io/secret-type: cluster` | The cluster generators of all ApplicationSets |
| Label | `env` | All ApplicationSets |
| Label | `cluster` | Not read |
| Label | `region` | `apps`; `templatePatch` of `addons` |
| Annotation | `aws_account_id` | `apps` |
| Annotation | `vpc_id` | `templatePatch` of `addons` |
| Annotation | `karpenter_node_role` | `templatePatch` of `addons` |
| Annotation | `karpenter_interruption_queue` | `templatePatch` of `addons` |
| Data | `name` | All ApplicationSets, as `{{ .name }}` |
| Data | `server` | Argo CD. The value is `https://kubernetes.default.svc`. |

## `tests/fixtures/clusters/<cluster>.yaml`

The render scripts read the cluster Secret values from this file.

| Key | Description |
|---|---|
| `stack` | The stack. Keep it equal to `stack` in `cluster.yaml`. |
| `name` | The cluster name. |
| `labels.env`, `labels.cluster`, `labels.region` | The labels of the cluster Secret. |
| `annotations.*` | The annotations of the cluster Secret. Use fake account IDs. |

## Value layers

| Target | Order | Source | Optional |
|---|---|---|---|
| Add-on | 1 | `addons/<addon>/values.yaml` | Yes |
| Add-on | 2 | `envs/<env>/addons/<addon>/values.yaml` | No. The folder is required: it enables the add-on. |
| Add-on | 3 | `envs/<env>/clusters/<cluster>/addons/<addon>/values.yaml` | Yes |
| Add-on | 4 | `valuesObject` from `templatePatch` | Set for six add-ons only |
| Application | 1 | `envs/<env>/apps/<app>/values.yaml` | Yes |
| Application | 2 | `envs/<env>/clusters/<cluster>/apps/<app>/values.yaml` | Yes |
| Application | 3 | `parameters` | Always set |

The add-on `argocd` uses layers 1 to 3 only.

### `valuesObject` keys

| Add-on | Keys |
|---|---|
| `aws-load-balancer-controller` | `clusterName`, `region`, `vpcId` |
| `karpenter` | `settings.clusterName`, `settings.interruptionQueue`, `controller.env` |
| `karpenter-config` | `clusterName`, `nodeRole` |
| `fluent-bit` | `clusterName`, `region` |
| `kube-prometheus-stack` | `prometheus.prometheusSpec.externalLabels.cluster` |

### `parameters` keys

| Key | Value |
|---|---|
| `global.ecrRegistry` | `<aws_account_id>.dkr.ecr.<region>.amazonaws.com` |
| `global.clusterName` | `name` of the cluster Secret |
| `targetGroupBinding.targetGroupARN` | annotation `target_group_arn.<app>` of the cluster Secret, or empty |
| `image.digest` | `image.digest` of `release.yaml` |
| `migrations.image.digest` | `migrations.digest` of `release.yaml`, or empty |

## Applications

| ApplicationSet | Application name | Project | Namespace |
|---|---|---|---|
| `argocd` | `<cluster>-argocd` | `platform` | `argocd` |
| `addons` | `<cluster>-<addon>` | `platform` | `namespace` of the stack entry |
| `apps` | `<cluster>-<app>` | `apps` | `realworld` |
