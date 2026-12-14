#!/usr/bin/env bash
# Render an application exactly as ArgoCD would: the `app` chart at release.yaml's chartVersion,
# the value files envs/<env>/apps/<a> -> envs/<env>/clusters/<cluster>/apps/<a>
# and the parameters that bootstrap/appset-apps.yaml sets from release.yaml and the cluster secret.
# The cluster secret annotations and labels come from tests/fixtures/clusters/<cluster>.yaml.
#
# The chart comes from a demo-helm-charts checkout: $CHARTS_DIR if set, else the tag v<chartVersion>.
# Set $CHARTS_REF to use a different branch, tag or commit.
#
#   scripts/render-app.sh <env> <cluster> <app>
set -euo pipefail

[[ $# -eq 3 ]] || { echo "usage: $0 <env> <cluster> <app>" >&2; exit 2; }
ENV_NAME=$1 CLUSTER=$2 APP=$3
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
META="$ROOT/tests/fixtures/clusters/$CLUSTER.yaml"
RELEASE="$ROOT/envs/$ENV_NAME/apps/$APP/release.yaml"
CHARTS_REPO_URL="https://github.com/vikbaranov/demo-helm-charts.git"

for tool in helm yq git; do
  command -v "$tool" >/dev/null || { echo "missing required tool: $tool" >&2; exit 2; }
done
[[ -f "$META" ]] || { echo "no cluster metadata fixture: $META" >&2; exit 1; }
[[ -f "$RELEASE" ]] || { echo "no release file: $RELEASE" >&2; exit 1; }
CHART_VERSION="$(yq -e '.chartVersion' "$RELEASE")"
CHARTS_REF="${CHARTS_REF:-v$CHART_VERSION}"

if [[ -z "${CHARTS_DIR:-}" ]]; then
  CHARTS_DIR="$(mktemp -d)"
  trap 'rm -rf -- "$CHARTS_DIR"' EXIT
  git -C "$CHARTS_DIR" init -q
  git -C "$CHARTS_DIR" fetch -q --depth 1 "$CHARTS_REPO_URL" "$CHARTS_REF"
  git -C "$CHARTS_DIR" checkout -q FETCH_HEAD
fi

args=()
for f in \
  "$ROOT/envs/$ENV_NAME/apps/$APP/values.yaml" \
  "$ROOT/envs/$ENV_NAME/clusters/$CLUSTER/apps/$APP/values.yaml"; do
  [[ -f "$f" ]] && args+=(-f "$f")
done

ECR="$(yq -e '.annotations.aws_account_id' "$META").dkr.ecr.$(yq -e '.labels.region' "$META").amazonaws.com"
[[ "$(yq -e '.version' "$CHARTS_DIR/charts/app/Chart.yaml")" == "$CHART_VERSION" ]] ||
  { echo "chart in $CHARTS_DIR is not version $CHART_VERSION" >&2; exit 1; }

# The chart schema accepts only sha256 digests: a release.yaml that CI has not filled in yet
# (TODO_*) is rendered with an all-zero digest.
digest() {
  local d
  d="$(yq -e "$1" "$RELEASE")"
  [[ "$d" =~ ^TODO_ ]] && d="sha256:$(printf '0%.0s' {1..64})"
  echo "$d"
}

helm template "$APP" "$CHARTS_DIR/charts/app" --namespace realworld \
  "${args[@]}" \
  --set "global.ecrRegistry=$ECR" \
  --set "global.clusterName=$(yq -e '.name' "$META")" \
  --set "targetGroupBinding.targetGroupARN=$(yq -e ".annotations[\"target_group_arn.$APP\"] // \"\"" "$META")" \
  --set "image.digest=$(digest .image.digest)" \
  --set "migrations.image.digest=$(digest .migrations.digest)"
