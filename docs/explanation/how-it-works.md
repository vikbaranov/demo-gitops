# How it works

This document explains how Argo CD turns the files of this repository into Applications on an EKS cluster.

## Overview

```mermaid
flowchart TD
  tf["Terraform: demo-infra, layer 40-platform"] --> argocd["Argo CD (Helm release argocd)"]
  tf --> repo["Secret gitops-repo (GitHub App)"]
  tf --> secret["cluster Secret<br/>labels: env, cluster, region<br/>annotations: aws_account_id, vpc_id,<br/>karpenter_node_role, karpenter_interruption_queue"]
  tf --> root["Application root → bootstrap/"]

  root --> projects["AppProjects platform, apps (wave -3)"]
  root --> config["Application argocd-config (wave -2)"]
  root --> asArgo["ApplicationSet argocd (wave -1)"]
  root --> asAddons["ApplicationSet addons (wave 0)"]
  root --> asApps["ApplicationSet apps (wave 1)"]

  secret -. read by .-> asArgo
  secret -. read by .-> asAddons
  secret -. read by .-> asApps

  asArgo --> appArgo["#lt;cluster#gt;-argocd"]
  asAddons --> appAddon["#lt;cluster#gt;-#lt;addon#gt;"]
  asApps --> appApp["#lt;cluster#gt;-#lt;app#gt;"]

  subgraph addonLayers["Value layers of an add-on (last wins)"]
    direction TB
    a1["addons/#lt;a#gt;/values.yaml"] --> a2["envs/#lt;env#gt;/addons/#lt;a#gt;/values.yaml"]
    a2 --> a3["envs/#lt;env#gt;/clusters/#lt;cluster#gt;/addons/#lt;a#gt;/values.yaml"]
    a3 --> a4["valuesObject from the cluster Secret"]
  end

  subgraph appLayers["Value layers of an application (last wins)"]
    direction TB
    p1["envs/#lt;env#gt;/apps/#lt;app#gt;/values.yaml"] --> p2["envs/#lt;env#gt;/clusters/#lt;cluster#gt;/apps/#lt;app#gt;/values.yaml"]
    p2 --> p3["parameters: global.*, image digests"]
  end

  addonLayers --> appAddon
  appLayers --> appApp
```

## The bootstrap chain

Terraform creates the start of the chain. The code is in the infra repository `vikbaranov/demo-infra`, layer `stacks/40-platform`, file `argocd.tf`. Each EKS cluster runs its own Argo CD. Terraform applies the layer one time for each cluster.

Terraform creates these objects in the namespace `argocd`:

| Object | Name | Purpose |
|---|---|---|
| Helm release `argo-cd` | `argocd` | Installs Argo CD. After the first sync, the Application `<cluster>-argocd` owns the release. Terraform ignores all later changes. |
| Secret with the label `argocd.argoproj.io/secret-type: repository` | `gitops-repo` | Gives Argo CD access to this repository through a GitHub App. |
| Secret with the label `argocd.argoproj.io/secret-type: cluster` | `<cluster>` | The cluster Secret. It points to the local cluster (`https://kubernetes.default.svc`). |
| Helm release `argocd-apps` | `argocd-root` | Creates the Application `root`. It syncs the path `bootstrap/` from the branch `main`. |

The Application `root` applies the files in `bootstrap/` in the order of their sync waves:

| Wave | File | Object |
|---|---|---|
| `-3` | `bootstrap/projects.yaml` | AppProjects `platform` and `apps`. |
| `-2` | `bootstrap/app-argocd-config.yaml` | Application `argocd-config`. It syncs `bootstrap/argocd-config/`. |
| `-1` | `bootstrap/appset-argocd.yaml` | ApplicationSet `argocd`. |
| `0` | `bootstrap/appset-addons.yaml` | ApplicationSet `addons`. |
| `1` | `bootstrap/appset-apps.yaml` | ApplicationSet `apps`. |

The Application `argocd-config` holds the resources that need the External Secrets CRDs:

- the ClusterSecretStores `aws-secrets-manager` and `aws-parameter-store`;
- the ExternalSecret `argocd-secret`;
- the ExternalSecret `argocd-notifications-secret`;
- the ECR token generator and the ExternalSecret `repo-ecr-charts`. This Secret gives Argo CD access to the ECR chart registry.

The CRDs come from the add-on `external-secrets` (wave `0`). The Application `argocd-config` retries without a limit until the CRDs exist. The root app does not wait for it.

## The cluster Secret

The cluster Secret tells the ApplicationSets which cluster exists and what its properties are. All three ApplicationSets select it with the label `argocd.argoproj.io/secret-type: cluster`.

The `name` field of the Secret data is the cluster name. The ApplicationSets use it as `{{ .name }}`. It sets the folder name `envs/<env>/clusters/<cluster>/` and the Application name prefix.

| Kind | Key | Example (from `tests/fixtures/clusters/dev-shared.yaml`) | Used by |
|---|---|---|---|
| Label | `env` | `dev` | All ApplicationSets. It selects the folder `envs/<env>/`. |
| Label | `cluster` | `dev-shared` | No ApplicationSet reads it. |
| Label | `region` | `us-east-1` | ApplicationSet `apps` (ECR URL). `templatePatch` of `addons` (`aws-load-balancer-controller`, `karpenter`, `fluent-bit`). |
| Annotation | `aws_account_id` | `"000000000000"` | ApplicationSet `apps` (ECR URL). |
| Annotation | `vpc_id` | `vpc-0123456789abcdef0` | `templatePatch` of `addons` (`aws-load-balancer-controller`). |
| Annotation | `karpenter_node_role` | `dev-shared-karpenter-node` | `templatePatch` of `addons` (`karpenter-config`). |
| Annotation | `karpenter_interruption_queue` | `dev-shared-karpenter` | `templatePatch` of `addons` (`karpenter`). |

The ApplicationSets use `goTemplateOptions: ["missingkey=error"]`. If the cluster Secret has no annotation that a template reads, the ApplicationSet fails.

Git holds no account IDs. The account ID comes from the cluster Secret only.

## The ApplicationSets

All three ApplicationSets set `preserveResourcesOnDeletion: true`. If Argo CD deletes a generated Application, the resources in the cluster stay.

### ApplicationSet `argocd`

Argo CD manages itself through this ApplicationSet.

- Generators: the cluster Secret × `envs/<env>/clusters/<cluster>/cluster.yaml` × `stacks/<stack>.yaml` × the folder `envs/<env>/addons/argocd`.
- Output: one Application `<cluster>-argocd` in the project `platform`.
- Value layers: the same three value files as the add-ons. There is no `valuesObject` and no `additionalResources`.
- Sync: `prune: false` and no `CreateNamespace`. A bad commit cannot delete Argo CD resources.
- The release name is `argocd` and the namespace is `argocd`. They match the Terraform Helm release.

### ApplicationSet `addons`

- Generators: the cluster Secret × `envs/<env>/clusters/<cluster>/cluster.yaml` × `stacks/<stack>.yaml` × the folders `envs/<env>/addons/*`. The folder `envs/<env>/addons/argocd` is excluded.
- Output: one Application `<cluster>-<addon>` for each add-on folder, in the project `platform`.
- Destination namespace: the `namespace` of the add-on in the stack.
- Sources:
  1. the Helm chart from the stack, with the value files and the `valuesObject`;
  2. this repository as `$values`;
  3. the path `additionalResources.path` of the stack, if it is set.
- Sync options: `CreateNamespace=true`, `ServerSideApply=true`, `SkipDryRunOnMissingResource=true`, `RespectIgnoreDifferences=true`.
- Pod Security: the namespace gets the label `pod-security.kubernetes.io/enforce`. The value is `privileged` for `monitoring` and `logging` and `baseline` for other namespaces. The namespace `kube-system` gets no label.
- `ignoreDifferences` ignores the `caBundle` of webhook configurations and the data of the Secret `aws-load-balancer-tls`. Some charts make new certificates on each render.

### ApplicationSet `apps`

- Generators: the cluster Secret × the files `envs/<env>/apps/*/release.yaml`.
- Output: one Application `<cluster>-<app>` for each `release.yaml`, in the project `apps`.
- Destination namespace: `realworld`, with the label `pod-security.kubernetes.io/enforce: restricted`.
- Chart: `app` from `<aws_account_id>.dkr.ecr.<region>.amazonaws.com/charts`, version `chartVersion` from `release.yaml`.
- This ApplicationSet does not read `cluster.yaml` or a stack.

## Stacks

A stack is a tested set of add-on chart versions. The file `stacks/<stack>.yaml` holds one entry for each add-on:

```yaml
  kube-prometheus-stack:
    chart: kube-prometheus-stack
    repoURL: https://prometheus-community.github.io/helm-charts
    version: "96.2.1"
    namespace: monitoring
    additionalResources:
      path: addons/kube-prometheus-stack/manifests
```

A cluster selects its stack in `envs/<env>/clusters/<cluster>/cluster.yaml`:

```yaml
stack: v1
```

A cluster can change the version of one add-on with `overrides.<addon>.version` in `cluster.yaml`. The ApplicationSet reads it with `dig "overrides" $a "version"`. If the key is not set, the stack version applies. The kind test uses this override:

```yaml
stack: v1
overrides:
  keda:
    version: "9.9.9-test"
```

`additionalResources.path` points to a kustomization. Argo CD applies it in the same Application as the chart. For `kube-prometheus-stack`, it adds the StorageClass `gp3`, the Grafana dashboards and two ExternalSecrets.

## Value layers

A value layer is one source of Helm values. Argo CD merges the value layers in a fixed order. A later value layer wins over an earlier one.

### Value layers of an add-on

| Order | Value layer | Scope |
|---|---|---|
| 1 | `addons/<addon>/values.yaml` | All environments and all clusters. |
| 2 | `envs/<env>/addons/<addon>/values.yaml` | One environment. |
| 3 | `envs/<env>/clusters/<cluster>/addons/<addon>/values.yaml` | One cluster. |
| 4 | `valuesObject` from `templatePatch` | Values from the cluster Secret. |

### Value layers of an application

| Order | Value layer | Scope |
|---|---|---|
| 1 | `envs/<env>/apps/<app>/values.yaml` | One environment. |
| 2 | `envs/<env>/clusters/<cluster>/apps/<app>/values.yaml` | One cluster. |
| 3 | `parameters` | Values from the cluster Secret and `release.yaml`. |

The cluster value layer for an application is `envs/<env>/clusters/<cluster>/apps/<app>/values.yaml`.

### Rule 1: every value file is optional

The ApplicationSets set `ignoreMissingValueFiles: true`. If a value file does not exist, Argo CD skips it. You do not need empty files for the value layers.

### Rule 2: `valuesObject` and `parameters` win over value files

Argo CD gives `parameters` and `valuesObject` a higher priority than `valueFiles`. A value file cannot change these keys. If you set one of these keys in a value file, Argo CD ignores your value.

The `templatePatch` of the ApplicationSet `addons` sets these `valuesObject` keys:

| Add-on | Keys | Source |
|---|---|---|
| `aws-load-balancer-controller` | `clusterName`, `region`, `vpcId` | `name`, label `region`, annotation `vpc_id` |
| `karpenter` | `settings.clusterName`, `settings.interruptionQueue`, `controller.env` | `name`, annotation `karpenter_interruption_queue`, label `region` (`AWS_REGION`) |
| `karpenter-config` | `clusterName`, `nodeRole` | `name`, annotation `karpenter_node_role` |
| `fluent-bit` | `clusterName`, `region` | `name`, label `region` |
| `kube-prometheus-stack` | `prometheus.prometheusSpec.externalLabels.cluster` | `name` |

Other add-ons get no `valuesObject`.

The ApplicationSet `apps` sets these `parameters`:

| Parameter | Source |
|---|---|
| `global.ecrRegistry` | `<aws_account_id>.dkr.ecr.<region>.amazonaws.com` from the cluster Secret |
| `global.clusterName` | `name` of the cluster Secret |
| `targetGroupBinding.targetGroupARN` | annotation `target_group_arn.<app>` of the cluster Secret, or empty |
| `image.digest` | `image.digest` in `release.yaml` |
| `migrations.image.digest` | `migrations.digest` in `release.yaml`, or empty |

### Rule 3: Helm merges maps but replaces lists and strings

Helm merges maps key by key. Helm replaces a list or a string as a whole.

- If you set one key of a map, the other keys of the map stay.
- If you set a list, your list replaces the full list of the earlier value layer.
- If you set a string, your string replaces the full string.

Example: `config.outputs` of `fluent-bit` is one multi-line string in `addons/fluent-bit/values.yaml`. If you change one line in a later value layer, you must copy the full `[OUTPUT]` block.

Example: `controller.env` of `karpenter` is a list in `valuesObject`. A value file cannot add items to this list.

### Rule 4: the env folder enables an add-on

The folder `envs/<env>/addons/<addon>/` enables the add-on in the environment. The ApplicationSet `addons` makes one Application for each folder.

Git does not keep empty folders. For this reason, some files contain only `{}`. For example, `envs/dev/addons/keda/values.yaml`. Do not delete these files. If you delete the file, you disable the add-on.

### Rule 5: a cluster value layer needs the env folder

If `envs/<env>/clusters/<cluster>/addons/<addon>/values.yaml` exists but `envs/<env>/addons/<addon>/` does not exist, the add-on is not enabled. Argo CD creates no Application. `make validate` does not render the file.

### Rule 6: an enabled add-on must be in the stack

If an add-on folder exists in `envs/<env>/addons/` but the add-on is not in the cluster's stack, the full ApplicationSet fails. This is on purpose. The guard is in `metadata.name` of the template:

```yaml
      name: >-
            {{- $a := .addon.path.basename -}}
            {{- if not (hasKey .addons $a) -}}
            {{- fail (printf "addon %q is enabled in envs/%s/addons but missing from stacks/%s.yaml" $a .metadata.labels.env .stack) -}}
            {{- end -}}
            {{- .name }}-{{ $a -}}
```

The ApplicationSet gets the condition `ErrorOccurred`. Argo CD keeps the existing Applications. The kind test checks this behaviour.

### Example: a cluster value layer of an add-on

Pull request #18 moves the Grafana CloudWatch data source to the cluster value layer `envs/dev/clusters/dev-shared/addons/kube-prometheus-stack/values.yaml`. Before that pull request, the data source is in `envs/dev/addons/kube-prometheus-stack/values.yaml`. The content of the file is:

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

The env folder `envs/dev/addons/kube-prometheus-stack/` exists, so the cluster value layer applies.

## Applications

### `release.yaml`

Each application has the file `envs/<env>/apps/<app>/release.yaml`:

```yaml
chartVersion: "0.3.1"
image:
  digest: "sha256:3095c85d6e2a26a23380dbd0dc887657e94f40c7746f16746000b65b8085a689"
migrations:
  digest: "sha256:7c484a26e6131ce805f89bc5ed0c4b03837364037f44e8c178e95e8642ce9295"
```

The release workflow of the backend repository `vikbaranov/realworld-backend-go` writes the image digests. The workflow does these steps:

1. It builds the images `backend` and `migrations`. It scans them with Trivy. If it finds no `CRITICAL` vulnerability, it pushes them to ECR.
2. It signs the images with cosign.
3. It gets a token of the GitHub App `demo-gitops-writer`.
4. It sets `image.digest` and `migrations.digest` in `envs/dev/apps/backend/release.yaml`.
5. It commits to `main` with the message `Release backend <sha>`.
6. It waits for the commit status `deploy/<cluster>-backend` from Argo CD. If the status is `failure` or the time limit ends, the workflow fails.

The workflow does not change `chartVersion`. A person changes `chartVersion` in a pull request.

### The delivery chain

No workflow starts a different workflow. A commit and a commit status connect the steps.

```mermaid
sequenceDiagram
  participant rel as realworld-backend-go, workflow release
  participant main as demo-gitops, branch main
  participant argo as Argo CD, cluster dev-shared
  participant pro as demo-gitops, workflow promote
  rel->>main: 1. Commit envs/dev/apps/backend/release.yaml
  argo->>main: 2. Sync, then commit status deploy/dev-shared-backend
  main-->>rel: 3. The job deploy-dev reads the status
  main-->>pro: 4. The status success starts the promotion
  pro->>main: 5. Pull request from promote/backend-prod
```

- Argo CD writes the status with a GitHub App. A status from `GITHUB_TOKEN` does not start a workflow.
- For the event `status`, GitHub uses `promote.yaml` of `main`.
- If Argo CD writes no status, the job `deploy-dev` fails at its time limit, and no pull request opens.

For the statuses and their credentials, see [Notifications](../reference/notifications.md). For the pull request, see [Promote an application](../how-to/promote-application.md).

### The chart `app`

All applications use the chart `app` from the repository `vikbaranov/demo-helm-charts`. A tag `v<version>` in that repository starts its release workflow. The workflow pushes the chart to the ECR repository `charts/app`. Argo CD reads the chart with the Secret `repo-ecr-charts`.

### Secrets

Applications get secrets through External Secrets. The add-on `external-secrets` installs the operator. The Application `argocd-config` creates two ClusterSecretStores:

| ClusterSecretStore | AWS service | Alias in the chart `app` |
|---|---|---|
| `aws-secrets-manager` | Secrets Manager | `secrets-manager` |
| `aws-parameter-store` | Parameter Store | `parameter-store` |

The ClusterSecretStores have no `auth` block. External Secrets uses EKS Pod Identity.
