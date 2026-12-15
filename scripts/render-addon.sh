#!/usr/bin/env bash
# Render an add-on exactly as ArgoCD would: the stack's chart version (or the cluster's override),
# the value files addons/<a> -> envs/<env>/addons/<a> -> envs/<env>/clusters/<cluster>/addons/<a>
# the valuesObject that templatePatch in bootstrap/appset-addons.yaml derives from the cluster secret
# and the stack's additionalResources.path.
# The cluster secret labels and annotations come from tests/fixtures/clusters/<cluster>.yaml.
#
#   scripts/render-addon.sh <env> <cluster> <addon>
set -euo pipefail

[[ $# -eq 3 ]] || { echo "usage: $0 <env> <cluster> <addon>" >&2; exit 2; }
ENV_NAME=$1 CLUSTER=$2 ADDON=$3
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
META="$ROOT/tests/fixtures/clusters/$CLUSTER.yaml"
CLUSTER_FILE="$ROOT/envs/$ENV_NAME/clusters/$CLUSTER/cluster.yaml"

for tool in helm yq kustomize; do
  command -v "$tool" >/dev/null || { echo "missing required tool: $tool" >&2; exit 2; }
done
[[ -f "$META" ]] || { echo "no cluster metadata fixture: $META" >&2; exit 1; }

STACK_FILE="$ROOT/stacks/$(yq -e '.stack' "$META").yaml"
ENTRY="$(ADDON=$ADDON yq -e '.addons[strenv(ADDON)]' "$STACK_FILE")" ||
  { echo "add-on $ADDON is missing from $STACK_FILE" >&2; exit 1; }
field() { yq -e ".$1" <<<"$ENTRY"; }

VERSION="$(field version)"
if [[ -f "$CLUSTER_FILE" ]]; then
  VERSION="$(ADDON=$ADDON V=$VERSION yq '.overrides[strenv(ADDON)].version // strenv(V)' "$CLUSTER_FILE")"
fi

# keep in sync with templatePatch in bootstrap/appset-addons.yaml
values_object() {
  ADDON=$ADDON yq -o=json '
    .name as $n | .labels.region as $region | .annotations as $an |
    {
      "aws-load-balancer-controller": {"clusterName": $n, "region": $region, "vpcId": $an.vpc_id},
      "karpenter": {"settings": {"clusterName": $n, "interruptionQueue": $an.karpenter_interruption_queue}, "controller": {"env": [{"name": "AWS_REGION", "value": $region}]}},
      "karpenter-config": {"clusterName": $n, "nodeRole": $an.karpenter_node_role},
      "fluent-bit": {"clusterName": $n, "region": $region},
      "kube-prometheus-stack": {"prometheus": {"prometheusSpec": {"externalLabels": {"cluster": $n}}}}
    }[strenv(ADDON)] // {}' "$META"
}

args=()
for f in \
  "$ROOT/addons/$ADDON/values.yaml" \
  "$ROOT/envs/$ENV_NAME/addons/$ADDON/values.yaml" \
  "$ROOT/envs/$ENV_NAME/clusters/$CLUSTER/addons/$ADDON/values.yaml"; do
  [[ -f "$f" ]] && args+=(-f "$f")
done
args+=(-f -)

REPO_URL="$(field repoURL)"
CHART="$(field chart)"
if [[ "$REPO_URL" == http* ]]; then
  chart_ref=("$CHART" --repo "$REPO_URL")
else
  chart_ref=("oci://$REPO_URL/$CHART")
fi

# --repo needs no entry in the local repository list, which is therefore ignored
# Some charts create a ServiceMonitor only if the cluster has the CRD, thus the render declares it.
values_object | HELM_REPOSITORY_CONFIG=/dev/null helm template "$ADDON" "${chart_ref[@]}" --version "$VERSION" --namespace "$(field namespace)" \
  --include-crds --api-versions monitoring.coreos.com/v1 --api-versions monitoring.coreos.com/v1/ServiceMonitor "${args[@]}"

EXTRA="$(yq '.additionalResources.path // ""' <<<"$ENTRY")"
if [[ -n "$EXTRA" ]]; then
  echo "---"
  kustomize build "$ROOT/$EXTRA"
fi
