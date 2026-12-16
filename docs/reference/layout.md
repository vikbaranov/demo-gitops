# Layout

```text
.
├── .github/
│   ├── CODEOWNERS
│   ├── pull_request_template.md
│   └── workflows/
│       ├── pr.yaml
│       └── promote.yaml
├── Makefile
├── addons/
│   └── <addon>/
│       ├── values.yaml
│       └── manifests/            (optional, additionalResources)
├── bootstrap/
│   ├── projects.yaml
│   ├── app-argocd-config.yaml
│   ├── appset-argocd.yaml
│   ├── appset-addons.yaml
│   ├── appset-apps.yaml
│   └── argocd-config/
├── envs/
│   └── <env>/
│       ├── addons/<addon>/values.yaml
│       ├── apps/<app>/
│       │   ├── release.yaml
│       │   └── values.yaml
│       └── clusters/<cluster>/
│           ├── cluster.yaml
│           ├── addons/<addon>/values.yaml
│           └── apps/<app>/values.yaml
├── scripts/
│   ├── render-addon.sh
│   ├── render-all.sh
│   └── render-app.sh
├── stacks/
│   └── <stack>.yaml
└── tests/
    ├── appset/
    │   ├── run.sh
    │   └── fixtures/
    ├── fixtures/clusters/<cluster>.yaml
    └── rules/
```

## Paths

| Path | Content |
|---|---|
| `.github/workflows/pr.yaml` | The pull request workflow. The job `validate` runs `make validate` and the rendered diff. The job `alert-rules` runs `make test-rules`. |
| `.github/workflows/promote.yaml` | The promotion workflow. It opens a pull request that copies a release file to a different environment. |
| `.github/pull_request_template.md` | The headings of a pull request body. |
| `Makefile` | The targets `validate`, `render`, `test-rules` and `test-appsets`. |
| `addons/<addon>/values.yaml` | Value layer 1 of an add-on: values for all environments. |
| `addons/<addon>/manifests/` | A kustomization with extra manifests. A stack entry points to it with `additionalResources.path`. |
| `addons/kube-prometheus-stack/manifests/dashboards/*.json` | Grafana dashboards. The kustomization makes a ConfigMap for each one. |
| `bootstrap/` | The path that the root app syncs. |
| `bootstrap/projects.yaml` | The AppProjects `platform` and `apps`. |
| `bootstrap/app-argocd-config.yaml` | The Application `argocd-config`. |
| `bootstrap/argocd-config/` | ClusterSecretStores and ExternalSecrets for Argo CD. |
| `bootstrap/appset-argocd.yaml` | The ApplicationSet `argocd`. |
| `bootstrap/appset-addons.yaml` | The ApplicationSet `addons`. |
| `bootstrap/appset-apps.yaml` | The ApplicationSet `apps`. |
| `envs/<env>/addons/<addon>/` | Enables the add-on in the environment. `values.yaml` is value layer 2. |
| `envs/<env>/apps/<app>/release.yaml` | Enables the application in the environment. Holds the chart version and the image digests. |
| `envs/<env>/apps/<app>/values.yaml` | Value layer 1 of an application. |
| `envs/<env>/clusters/<cluster>/cluster.yaml` | The stack and the version overrides of a cluster. |
| `envs/<env>/clusters/<cluster>/addons/<addon>/values.yaml` | Value layer 3 of an add-on: values for one cluster. |
| `envs/<env>/clusters/<cluster>/apps/<app>/values.yaml` | Value layer 2 of an application: values for one cluster. |
| `scripts/render-*.sh` | Scripts that render add-ons and applications like Argo CD. |
| `stacks/<stack>.yaml` | The chart, repository, version and namespace of each add-on. |
| `tests/appset/run.sh` | The kind test of `bootstrap/`. |
| `tests/appset/fixtures/` | Files that the kind test copies over the repository. |
| `tests/fixtures/clusters/<cluster>.yaml` | The cluster Secret values for the render scripts. |
| `tests/rules/` | The unit tests of the alert rules. |
| `.tmp/` | Output of `make render` and `make test-rules`. Git ignores it. |
