# Add an application

Use this guide to deploy a new service with the chart `app`. In this guide, `<app>` is the application name, for example `backend`.

## Before you start

- Push the service images to ECR in the account of the cluster. The chart reads the registry from `global.ecrRegistry`.
- Find the version of the chart `app`. The repository `vikbaranov/demo-helm-charts` releases the chart with tags `v<version>`. The file `charts/app/values.yaml` in that repository lists all chart values.
- Put the secrets of the service in Secrets Manager or Parameter Store.

## Procedure

1. Create the file `envs/<env>/apps/<app>/release.yaml`:

   ```yaml
   chartVersion: "0.3.1"
   image:
     digest: "sha256:<digest>"
   migrations:
     digest: "sha256:<digest>"
   ```

2. If the service has no migrations image, remove the `migrations` key.
3. Create the file `envs/<env>/apps/<app>/values.yaml`. Set the image names and the service settings. This is a part of `envs/dev/apps/backend/values.yaml`:

   ```yaml
   image:
     name: backend

   migrations:
     enabled: true
     image:
       name: migrations

   env:
     PORT: "8080"
     POSTGRES_SSLMODE: verify-full
     POSTGRES_DB: realworld
   ```

4. If the service needs secrets, set `externalSecret`. Use the store alias `secrets-manager` or `parameter-store`:

   ```yaml
   externalSecret:
     enabled: true
     data:
       - secretKey: POSTGRES_PORT
         store: parameter-store
         key: /infra/dev/us-east-1/data/db_port
       - secretKey: JWT_KEY
         store: secrets-manager
         key: apps/backend
         property: jwt_key
   ```

5. If one cluster needs different values, create `envs/<env>/clusters/<cluster>/apps/<app>/values.yaml`.
6. Do not set `global.ecrRegistry`, `global.clusterName`, `image.digest` or `migrations.image.digest` in a value file. The ApplicationSet `apps` sets them as `parameters`. Value files cannot change them.
7. Run `make validate`. The script `scripts/render-app.sh` gets the chart from the tag `v<chartVersion>` of `vikbaranov/demo-helm-charts`.
8. Open a pull request and merge it.

## Result

The ApplicationSet `apps` makes the Application `<cluster>-<app>` for each cluster of the environment. The namespace is `realworld`.

## Update the release from CI

The release workflow of `vikbaranov/realworld-backend-go` updates `envs/dev/apps/backend/release.yaml` after each push to `main`:

1. It pushes the images and reads their digests.
2. It gets a token of the GitHub App `demo-gitops-writer`. The token has write access to this repository.
3. It sets `image.digest` and `migrations.digest` with `yq`.
4. It commits and pushes to `main`.

To get the same flow for a new service, add a similar workflow to the service repository. The workflow does not change `chartVersion`. Change `chartVersion` in a pull request.

## Placeholder digests

`scripts/render-app.sh` accepts a digest that starts with `TODO_`. It renders such a digest as `sha256:` and 64 zeros. Use this only until CI writes the first real digest. Argo CD does not replace the placeholder.
