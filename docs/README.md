# Documentation

This repository holds the Argo CD configuration of the RealWorld demo on AWS EKS.

## Explanation

| Document | Content |
|---|---|
| [How it works](explanation/how-it-works.md) | The bootstrap chain, the cluster Secret, the ApplicationSets, the stacks, the value layers and the delivery chain from a release to a promotion. |

## How-to guides

| Guide | Task |
|---|---|
| [Add a cluster](how-to/add-cluster.md) | Connect a new EKS cluster to this repository. |
| [Add an environment](how-to/add-environment.md) | Create a new environment folder in `envs/`. |
| [Add an application](how-to/add-application.md) | Deploy a new service with the `app` chart. |
| [Add an add-on](how-to/add-addon.md) | Add a cluster add-on to a stack and enable it. |
| [Override values](how-to/override-values.md) | Change add-on or application values for one environment or one cluster. |
| [Upgrade an add-on](how-to/upgrade-addon.md) | Change the chart version of an add-on. |
| [Validate changes](how-to/validate-changes.md) | Render and check the manifests before you merge. |
| [Promote an application](how-to/promote-application.md) | Copy a release from one environment to a different environment, and roll it back. |

## Reference

| Document | Content |
|---|---|
| [Layout](reference/layout.md) | The directory tree and the content of each path. |
| [Files](reference/files.md) | The keys of `cluster.yaml`, `release.yaml` and `stacks/<stack>.yaml`, the cluster Secret and the value layers. |
| [Commands](reference/commands.md) | The Make targets and the scripts. |
| [Notifications](reference/notifications.md) | The notification triggers, the commit statuses and the credentials. |
