# Override values

Use this guide to change the values of an add-on or an application for one environment or one cluster. For the theory, see [Value layers](../explanation/how-it-works.md#value-layers).

## Select the value layer

| Scope | Add-on file | Application file |
|---|---|---|
| All environments | `addons/<addon>/values.yaml` | — |
| One environment | `envs/<env>/addons/<addon>/values.yaml` | `envs/<env>/apps/<app>/values.yaml` |
| One cluster | `envs/<env>/clusters/<cluster>/addons/<addon>/values.yaml` | `envs/<env>/clusters/<cluster>/apps/<app>/values.yaml` |

## Override values for one environment

1. Open `envs/<env>/addons/<addon>/values.yaml`.
2. If the file contains only `{}`, replace `{}` with your values.
3. Write only the keys that you change.
4. Run `make validate`.

## Override values for one cluster

1. Make sure that `envs/<env>/addons/<addon>/` exists. If it does not exist, the cluster file has no effect.
2. Create `envs/<env>/clusters/<cluster>/addons/<addon>/values.yaml`.
3. Write only the keys that you change.
4. Run `make validate`.
5. In the pull request, examine the rendered diff. Make sure that only `<cluster>` changes.

Example: `envs/dev/clusters/dev-shared/addons/kube-prometheus-stack/values.yaml` (from pull request #18) adds the CloudWatch data source for `dev-shared` only:

```yaml
grafana:
  additionalDataSources:
    # Credentials come from the Grafana Pod Identity role.
    - name: CloudWatch
      type: cloudwatch
      uid: cloudwatch
      access: proxy
      jsonData:
        authType: default
        defaultRegion: us-east-1
```

For an application, use `envs/<env>/clusters/<cluster>/apps/<app>/values.yaml`. Example from `envs/dev/clusters/dev-shared/apps/backend/values.yaml`:

```yaml
ingress:
  weight: 0
  annotations:
    alb.ingress.kubernetes.io/load-balancer-name: dev-shared-backend
```

## Limits

1. Do not set a key that `valuesObject` or `parameters` sets. Argo CD ignores the value in the file. The keys are:

   | Target | Keys |
   |---|---|
   | `aws-load-balancer-controller` | `clusterName`, `region`, `vpcId` |
   | `external-dns` | `txtOwnerId` |
   | `karpenter` | `settings.clusterName`, `settings.interruptionQueue`, `controller.env` |
   | `karpenter-config` | `clusterName`, `nodeRole` |
   | `fluent-bit` | `clusterName`, `region` |
   | `kube-prometheus-stack` | `prometheus.prometheusSpec.externalLabels.cluster` |
   | Applications | `global.ecrRegistry`, `global.clusterName`, `image.digest`, `migrations.image.digest` |

2. If you set a list, write the full list. Helm replaces lists. It does not merge them.
3. If you set a string, write the full string. For example, if you change `config.outputs` of `fluent-bit`, copy the full `[OUTPUT]` block from `addons/fluent-bit/values.yaml`.
4. Do not delete a file that contains only `{}`. The file keeps the add-on enabled.
5. Do not put secret values in a value file. Use `externalSecret` for applications or an ExternalSecret in `additionalResources` for add-ons.
6. The chart version is not a value. To change it, see [Upgrade an add-on](upgrade-addon.md).
