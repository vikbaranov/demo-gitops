# Add an environment

Use this guide to add an environment, for example `stage`. The label `env` of the cluster Secret selects the folder `envs/<env>/`. No other file names the environment.

## Procedure

1. Create the folder `envs/<env>/addons/<addon>/` for each add-on that you want in the environment.
2. Put a `values.yaml` in each add-on folder. If you have no values, write `{}`:

   ```yaml
   {}
   ```

3. Create `envs/<env>/addons/argocd/values.yaml`. Without this folder, Argo CD does not manage itself in the environment.
4. Make sure that each add-on folder name is a key in the stack of the clusters. If it is not, the ApplicationSet `addons` fails.
5. If the environment has applications, add them. See [Add an application](add-application.md).
6. Add the first cluster. See [Add a cluster](add-cluster.md).
7. Run `make validate`.
8. In the infra repository, set the Terraform variable `env` of the layer `40-platform` to the new environment name. Terraform writes it to the label `env` of the cluster Secret.

## Example

The environment `dev` has this structure:

```text
envs/dev/
├── addons/
│   ├── argocd/values.yaml
│   ├── aws-load-balancer-controller/values.yaml
│   ├── ...
│   └── reloader/values.yaml
├── apps/
│   └── backend/
│       ├── release.yaml
│       └── values.yaml
└── clusters/
    └── dev-shared/
        ├── apps/backend/values.yaml
        └── cluster.yaml
```

## Limits

- The kind test in `tests/appset/run.sh` checks the environment `dev` only.
- The release workflow of the backend writes to `envs/dev/apps/backend/release.yaml` only. For a new environment, change the release process of the application. Or copy the release from `dev` with the workflow `promote`. See [Promote an application](promote-application.md).
