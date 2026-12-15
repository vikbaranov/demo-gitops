# Notifications

Argo CD sends notifications to Telegram and writes commit statuses to GitHub. The configuration is in `addons/argocd/values.yaml`, under `notifications`.

## Triggers

| Trigger | Condition | Service | Subscription |
|---|---|---|---|
| `on-sync-failed` | The sync phase is `Error` or `Failed`. | `telegram` | `notifications.subscriptions` in `envs/<env>/addons/argocd/values.yaml`. All Applications. |
| `on-health-degraded` | The health is `Degraded`. | `telegram` | Same. |
| `on-deployed` | The sync phase is `Succeeded`, the sync status is `Synced` and the health is `Healthy`. Argo CD sends the message one time for each synced revision of the Application. | `telegram` | Same. |
| `on-deploy-status` | See [Commit statuses](#commit-statuses). | `github` | An annotation in the template of the ApplicationSet `apps`. Only the Applications `<cluster>-<app>` have it. |

## Commit statuses

Argo CD writes a commit status on the commit of `main` that it resolved when the sync started. This commit can be newer than the commit that changed the release file. The release workflow of an application reads this status to get the result of the rollout. It must accept a status on the release commit or on a newer commit of `main`.

| Field | Value |
|---|---|
| Repository | The source of the Application that has `ref`. This is this repository. |
| Commit | The revision of that source in `status.operationState.syncResult.revisions`. |
| Context | `deploy/<application name>`, for example `deploy/dev-shared-backend`. |

| State | Condition |
|---|---|
| `pending` | The sync phase is `Running`, the retry count is less than 2 and the sync has its revisions. |
| `success` | The sync phase is `Succeeded`, the sync status is `Synced` and the health is `Healthy`. |
| `failure` | The sync phase is `Error` or `Failed`. Or the sync phase is `Running` and the retry count is 2 or more. Or the sync phase is `Succeeded`, the sync status is `Synced` and the health is `Degraded`. |

- Argo CD writes a status again after each change of the state. The newest status of a context is the current state.
- If a commit does not change the manifests of an Application, Argo CD does not sync the Application. Then the commit gets no status for that Application.
- A sync that fails stays in the phase `Running` between the retries. The status `failure` comes at the second retry, approximately 30 seconds after the first failure. If a later retry is successful, Argo CD writes `success`.
- A Deployment becomes `Degraded` after its `progressDeadlineSeconds`.
- Each time the health changes from `Progressing` to `Healthy`, Argo CD writes `success` again on the same commit. A scale-up or a replaced pod causes this change. GitHub accepts 1000 statuses for each commit and context. After that, GitHub rejects new statuses for that commit and context.

## Credentials

The ExternalSecret `argocd-notifications-secret` reads these values from Secrets Manager:

| Key of the Secret | Secrets Manager secret | Property |
|---|---|---|
| `telegram-token` | `alertmanager/telegram` | `bot_token` |
| `github-app-id` | `argocd/github-app` | `app_id` |
| `github-installation-id` | `argocd/github-app` | `installation_id` |
| `github-private-key` | `argocd/github-app` | `private_key` |

The GitHub App must have the repository permission `Commit statuses: Read and write`.

If a GitHub value is missing or the private key is not valid, the notifications controller cannot load its configuration. Then it sends no notification to Telegram or to GitHub.
