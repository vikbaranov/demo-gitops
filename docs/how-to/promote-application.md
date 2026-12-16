# Promote an application

Use this guide to copy the release of an application from one environment to a different environment, for example from `dev` to `prod`. A promotion copies `envs/<from>/apps/<app>/release.yaml` to `envs/<to>/apps/<app>/release.yaml`. The target environment gets the same chart version and the same image digests.

The environment `prod` has no cluster. No Application reads `envs/prod/`. A promotion to `prod` changes only the file.

## Automatic promotion from dev

After each sync, Argo CD writes the commit status `deploy/<cluster>-<app>` on the GitOps commit that it synced. When this status is `success` and the cluster name starts with `dev-`, the workflow `promote` opens the promotion pull request. It copies `envs/dev/apps/<app>/release.yaml` of that commit to `envs/prod/apps/<app>/release.yaml`. The title of the pull request is `Promote <app> to prod`. Thus the pull request contains only a release that runs in `dev`.

The workflow skips an application that has no `envs/prod/apps/<app>/release.yaml`. The other statuses (`pending`, `failure`) and the statuses of other contexts start a run that skips all jobs.

To promote, examine and merge the pull request. See steps 5 to 7 below. For the full chain from the backend release to this pull request, see [The delivery chain](../explanation/how-it-works.md#the-delivery-chain).

## Before you start

- Make sure that `envs/<to>/apps/<app>/release.yaml` exists. If it does not, add the application to the environment first. See [Add an application](add-application.md).
- Make sure that the release works in the source environment.

## Promote by hand

1. Open **Actions** in GitHub. Select the workflow `promote`.
2. Select **Run workflow**. Use the branch `main`.
3. Set the inputs:

   | Input | Default | Description |
   |---|---|---|
   | `app` | `backend` | The application name. |
   | `from` | `dev` | The source environment. |
   | `to` | `prod` | The target environment. |

4. Wait for the run to end.
5. Open the pull request `Promote <app> to <to>`. Examine the diff of `release.yaml`. It shows the chart version and the digests before and after the promotion.
6. Make sure that the checks `validate` and `alert-rules` passed. The check `validate` renders only environments that have a cluster. Thus it does not check the release file of `prod`.
7. Approve and merge the pull request. A code owner must approve it.

To start the workflow from a terminal, run:

```sh
gh workflow run promote -f app=backend -f from=dev -f to=prod
```

If the two files are equal, the run opens no pull request.

The branch of the pull request is `promote/<app>-<to>`. If a promotion pull request of the same application and target is open, a new run updates it.

## Roll back

1. Open the merged promotion pull request.
2. Select **Revert**. GitHub opens a pull request that restores the previous `release.yaml`.
3. Approve and merge the revert pull request.

A rollback restores the chart version and the image digests. It does not restore the database schema.

## Limits

- The workflow never pushes to `main`. It pushes only the promotion branch.
- The workflow copies `release.yaml` only. It does not copy `values.yaml`.
- The workflow uses a token of the GitHub App `demo-gitops-writer`. It reads the variable `GITOPS_WRITER_CLIENT_ID` and the secret `GITOPS_WRITER_PRIVATE_KEY` of this repository. The App must have the repository permissions `Contents: Read and write` and `Pull requests: Read and write`.
