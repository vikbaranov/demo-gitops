# Add a cluster

Use this guide to connect a new EKS cluster to this repository. Each cluster runs its own Argo CD.

## Before you start

- Select the environment of the cluster, for example `dev`. If the environment does not exist, see [Add an environment](add-environment.md).
- Select the cluster name, for example `dev-blue`. The name must be the same in Terraform and in this repository.
- Select the stack, for example `v1`.

## 1. Add the cluster files

1. Create the file `envs/<env>/clusters/<cluster>/cluster.yaml`:

   ```yaml
   stack: v1
   ```

2. If the cluster needs a different add-on version, add `overrides.<addon>.version`:

   ```yaml
   stack: v1
   overrides:
     keda:
       version: "<version>"
   ```

3. Create the file `tests/fixtures/clusters/<cluster>.yaml`. Copy `tests/fixtures/clusters/dev-shared.yaml` and change the values:

   ```yaml
   stack: v1
   name: dev-shared
   labels:
     env: dev
     cluster: dev-shared
     region: us-east-1
   annotations:
     aws_account_id: "000000000000"
     vpc_id: vpc-0123456789abcdef0
     karpenter_node_role: dev-shared-karpenter-node
     karpenter_interruption_queue: dev-shared-karpenter
   ```

4. Set `stack` in the fixture to the same value as in `cluster.yaml`. The render scripts read the stack from the fixture.
5. Use fake values for `aws_account_id` and `vpc_id`. Do not put real account IDs in Git.

`make validate` renders every folder in `envs/*/clusters/`. If the fixture does not exist, `make validate` fails.

## 2. Add the optional cluster value layers

1. If an add-on needs values for this cluster only, create `envs/<env>/clusters/<cluster>/addons/<addon>/values.yaml`.
2. If an application needs values for this cluster only, create `envs/<env>/clusters/<cluster>/apps/<app>/values.yaml`.

For the rules, see [Override values](override-values.md).

## 3. Validate and merge

1. Run `make validate`. See [Validate changes](validate-changes.md).
2. Open a pull request and merge it to `main`.

## 4. Create the cluster in Terraform

The infra repository `vikbaranov/demo-infra` creates the cluster. The layer `stacks/40-platform` installs Argo CD and creates the cluster Secret.

1. Add the cluster to the infra repository. Follow the documentation of that repository.
2. Apply the layer `40-platform` for the new cluster.

The layer creates the cluster Secret `<cluster>` in the namespace `argocd`:

| Kind | Key | Value |
|---|---|---|
| Label | `argocd.argoproj.io/secret-type` | `cluster` |
| Label | `env` | the environment |
| Label | `cluster` | the cluster name |
| Label | `region` | the AWS Region |
| Annotation | `aws_account_id` | the AWS account ID |
| Annotation | `vpc_id` | the VPC ID |
| Annotation | `karpenter_node_role` | the name of the Karpenter node role |
| Annotation | `karpenter_interruption_queue` | the name of the Karpenter interruption queue |
| Data | `name` | the cluster name |
| Data | `server` | `https://kubernetes.default.svc` |

The layer also creates the Secret `gitops-repo` and the root app. The root app syncs `bootstrap/`.

## 5. Verify

1. Set the kube context of the new cluster. Use `AWS_PROFILE=<profile>` if you need a profile.
2. List the Applications:

   ```sh
   kubectl -n argocd get applications
   ```

3. Make sure that these Applications exist:
   - `root` and `argocd-config`;
   - `<cluster>-argocd`;
   - `<cluster>-<addon>` for each folder in `envs/<env>/addons/`;
   - `<cluster>-<app>` for each file `envs/<env>/apps/<app>/release.yaml`.
4. If no add-on Application exists, examine the ApplicationSet `addons`:

   ```sh
   kubectl -n argocd get applicationset addons -o jsonpath='{.status.conditions}'
   ```

If `cluster.yaml` does not exist, the ApplicationSets `argocd` and `addons` make no Applications for the cluster. The ApplicationSet `apps` does not read `cluster.yaml`. It makes the application Applications anyway.

## Limits

These files contain the Region `us-east-1`. If the new cluster is in a different Region, change them first:

- `bootstrap/argocd-config/cluster-secret-stores.yaml`;
- `bootstrap/argocd-config/ecr-charts-repo.yaml`;
- `bootstrap/projects.yaml` (`sourceRepos` of the project `apps`);
- `addons/kyverno-policies/values.yaml`.
