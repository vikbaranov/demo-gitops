# Validate changes

Use this guide to check a change before you merge it.

## Install the tools

`make validate` needs these tools:

| Tool | Version in CI |
|---|---|
| `helm` | `v4.3.3` |
| `yq` (mikefarah) | `v4.54.3` |
| `kubeconform` | `v0.8.0` |
| `kustomize` | `v5.8.3` |
| `jq` | — |
| `git` | — |

## Render the manifests

1. Run:

   ```sh
   make render
   ```

2. Open `.tmp/rendered/<env>/<cluster>/<name>.yaml`. There is one file for each add-on and each application.

To write to a different folder, set `RENDERED`:

```sh
make render RENDERED=/tmp/rendered
```

To render one add-on or one application, use the scripts. See [Commands](../reference/commands.md).

The scripts render like Argo CD. They use the same value layers and the same `valuesObject` and `parameters`. They read the cluster Secret values from `tests/fixtures/clusters/<cluster>.yaml`.

## Validate the manifests

1. Run:

   ```sh
   make validate
   ```

2. Make sure that the command ends without an error.

`make validate` does these checks:

1. It runs `make render`.
2. It makes sure that each Grafana dashboard in `addons/*/manifests/dashboards/` has `uid`, `title` and `panels`.
3. It checks `bootstrap/` with `kubeconform`.
4. It checks the rendered manifests with `kubeconform`. It skips CustomResourceDefinitions.
5. It makes sure that each add-on in `stacks/*.yaml` has a `version`.
6. It makes sure that no file in `bootstrap/`, `addons/`, `envs/` or `stacks/` has `kind: Secret`.

## Examine the pull request

The workflow `.github/workflows/pr.yaml` runs on each pull request. It has two jobs that run in parallel: `validate` and `alert-rules`.

1. Open the pull request checks. Find the job `validate`.
2. Make sure that the step `Validate` passed. This step runs `make validate`.
3. Make sure that the job `alert-rules` passed. This job runs `make test-rules`.
4. Open the summary of the job `validate`. Find the section `Rendered manifests diff`.
5. Make sure that the diff shows only the changes that you expect.

The diff compares the rendered manifests of the target branch and of the pull request. It uses the scripts of the pull request for both sides. It replaces generated certificates with `GENERATED`. The diff step is for information only. It does not fail the job. It also runs if the step `Validate` fails. If the render fails, there is no diff.

## Test the alert rules

`make test-rules` checks the PrometheusRules of the add-ons with `promtool`. It also runs the unit tests in `tests/rules/`. The job `alert-rules` of the pull request workflow runs it too.

1. Install `yq` and start Docker.
2. Run this command:

   ```bash
   make test-rules
   ```

3. Make sure that the output shows `SUCCESS` for the check and for the tests.

If you add or change a rule, add a test case to `tests/rules/<name>.test.yaml`.

## Test the ApplicationSets on kind

`make test-appsets` tests `bootstrap/` on a local kind cluster. Use it after you change a file in `bootstrap/`.

1. Install `kind`, `helm`, `kubectl`, `yq`, `jq`, `rsync`, `git` and `kubeconform`.
2. Run:

   ```sh
   make test-appsets
   ```

3. Make sure that the output ends with `test-appsets: all assertions passed`.

The test does these steps:

1. It creates the kind cluster `gitops-test` with its own kubeconfig. It does not change your kube contexts.
2. It installs Argo CD with the version from `stacks/v1.yaml`.
3. It copies this repository and `tests/appset/fixtures/` into a Git server in the cluster.
4. It creates the cluster Secret `dev-shared` and the root app like Terraform.
5. Phase 1: it checks the names and the specs of the generated Applications.
6. Phase 2: it enables the add-on `bogus`, which is not in the stack. It checks that the ApplicationSet `addons` gets `ErrorOccurred` and that all Applications stay.

To keep the cluster after the test, run:

```sh
KEEP_CLUSTER=1 make test-appsets
```

The test fixtures add the application `web` and the cluster `dev-green`. The cluster `dev-green` has no cluster Secret, so the test expects no Applications for it.
