#!/usr/bin/env bash
# Acceptance test for bootstrap/ (AppProjects + ApplicationSets) on a throwaway kind cluster.
#
#   1. kind cluster `gitops-test` (own kubeconfig: other kube contexts are never touched)
#   2. ArgoCD from the chart version pinned in stacks/v1.yaml
#   3. a temporary copy of this repository + tests/appset/fixtures, served by an in-cluster `git daemon`
#   4. cluster secret `dev-shared` and root app as created by Terraform
#   5. assertions on the generated Applications; phase 2 enables an add-on missing from the stack
#
# KEEP_CLUSTER=1 keeps the cluster (and prints how to reach it).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CLUSTER=gitops-test
KIND_NODE_IMAGE="kindest/node:v1.37.0@sha256:a1ed56cfb0e7b93589bdf97c8cd566405a265939e3620fc4f5de89adff580ae5"
# alpine/git ships without git-daemon, so use plain alpine + the pinned git-daemon package
GIT_IMAGE="alpine:3.24.4@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf"
GIT_DAEMON_PKG="git-daemon=2.54.1-r0"
REPO_URL="https://github.com/vikbaranov/demo-gitops.git"
TEST_REPO_URL="git://git-server.argocd.svc.cluster.local/demo-gitops.git"
PHASE1_TIMEOUT=180
PHASE2_TIMEOUT=60

for tool in kind helm kubectl yq jq rsync git kubeconform; do
  command -v "$tool" >/dev/null || { echo "missing required tool: $tool" >&2; exit 2; }
done

WORK="$(mktemp -d)"
export KUBECONFIG="$WORK/kubeconfig"
# isolate helm from the user's repository list and cache
export HELM_REPOSITORY_CONFIG="$WORK/helm/repositories.yaml" HELM_REPOSITORY_CACHE="$WORK/helm/cache"

cleanup() {
  local rc=$?
  if [[ "${KEEP_CLUSTER:-0}" == "1" ]]; then
    echo "KEEP_CLUSTER=1: cluster kept. export KUBECONFIG=$KUBECONFIG"
  else
    kind delete cluster --name "$CLUSTER" --kubeconfig "$KUBECONFIG" >/dev/null 2>&1 || true
    rm -rf "$WORK"
  fi
  exit "$rc"
}
trap cleanup EXIT

log() { printf '\n==> %s\n' "$*"; }

FAILURES=0
pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1"; FAILURES=$((FAILURES + 1)); }
# expect <description> <expected> <actual>
expect() { if [[ "$2" == "$3" ]]; then pass "$1"; else fail "$1 (expected: ${2//$'\n'/ }, got: ${3//$'\n'/ })"; fi; }

ARGOCD_VERSION="$(yq -e '.addons.argocd.version' "$ROOT/stacks/v1.yaml")"
EXTERNAL_SECRETS_VERSION="$(yq -e '.addons."external-secrets".version' "$ROOT/stacks/v1.yaml")"

# ---------------------------------------------------------------- cluster + ArgoCD
log "kind cluster $CLUSTER"
kind delete cluster --name "$CLUSTER" --kubeconfig "$KUBECONFIG" >/dev/null 2>&1 || true
kind create cluster --name "$CLUSTER" --image "$KIND_NODE_IMAGE" --kubeconfig "$KUBECONFIG" --wait 120s

log "ArgoCD chart argo-cd $ARGOCD_VERSION"
helm install argocd argo-cd --repo https://argoproj.github.io/argo-helm --version "$ARGOCD_VERSION" \
  --namespace argocd --create-namespace --wait --timeout 5m

# ---------------------------------------------------------------- test repository
log "temporary repository copy in $WORK/repo"
mkdir -p "$WORK/repo"
rsync -a --exclude .git --exclude .superpowers --exclude /tests "$ROOT/" "$WORK/repo/"
rsync -a --checksum "$ROOT/tests/appset/fixtures/" "$WORK/repo/"
{ grep -rlF "$REPO_URL" "$WORK/repo" || true; } | while read -r f; do
  sed -i.bak "s#${REPO_URL}#${TEST_REPO_URL}#g" "$f" && rm -f "$f.bak"
done
# stack-only add-on: listed in the stack, no envs/dev/addons/ directory
yq -i '.addons.not-enabled = .addons.keda' "$WORK/repo/stacks/v1.yaml"
git -C "$WORK/repo" init -q -b main
git -C "$WORK/repo" add -A
git -C "$WORK/repo" -c user.name=test -c user.email=test@example.invalid commit -q -m "test fixture"

# publish_repo: copy the current state of $WORK/repo as a bare repository into the git server pod
publish_repo() {
  rm -rf "$WORK/bare" && mkdir -p "$WORK/bare"
  git clone -q --bare "$WORK/repo" "$WORK/bare/demo-gitops.git"
  tar -C "$WORK/bare" -cf - demo-gitops.git | kubectl -n argocd exec -i deploy/git-server -- sh -c \
    'rm -rf /srv/tmp && mkdir -p /srv/tmp && tar --no-same-owner -xf - -C /srv/tmp &&
     rm -rf /srv/git/demo-gitops.git && mv /srv/tmp/demo-gitops.git /srv/git/'
}

log "in-cluster git server"
kubectl apply -f - <<EOF
apiVersion: apps/v1
kind: Deployment
metadata: {name: git-server, namespace: argocd}
spec:
  replicas: 1
  selector: {matchLabels: {app: git-server}}
  template:
    metadata: {labels: {app: git-server}}
    spec:
      containers:
        - name: git
          image: ${GIT_IMAGE}
          command: [sh, -c]
          args:
            - apk add --no-cache ${GIT_DAEMON_PKG} && mkdir -p /srv/git && git config --global --add safe.directory '*' &&
              exec git daemon --reuseaddr --export-all --base-path=/srv/git /srv/git
          ports: [{containerPort: 9418}]
          readinessProbe: {tcpSocket: {port: 9418}, periodSeconds: 2}
          volumeMounts: [{name: srv, mountPath: /srv}]
      volumes: [{name: srv, emptyDir: {}}]
---
apiVersion: v1
kind: Service
metadata: {name: git-server, namespace: argocd}
spec:
  selector: {app: git-server}
  ports: [{port: 9418, targetPort: 9418}]
EOF
kubectl -n argocd rollout status deploy/git-server --timeout 120s
publish_repo

# ---------------------------------------------------------------- objects created by Terraform
log "cluster secret dev-shared (as created by Terraform)"
kubectl apply -f - <<'EOF'
apiVersion: v1
kind: Secret
metadata:
  name: dev-shared
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: cluster
    env: dev
    cluster: dev-shared
    region: us-east-1
  annotations:
    aws_account_id: "000000000000"
    vpc_id: vpc-0123456789abcdef0
    karpenter_node_role: dev-shared-karpenter-node
    karpenter_interruption_queue: dev-shared-karpenter
    target_group_arn.backend: arn:aws:elasticloadbalancing:us-east-1:000000000000:targetgroup/dev-shared-backend/0123456789abcdef
type: Opaque
stringData:
  name: dev-shared
  server: https://kubernetes.default.svc
  config: '{"tlsClientConfig":{"insecure":false}}'
EOF

log "root app (as created by Terraform)"
kubectl apply -f - <<EOF
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: root
  namespace: argocd
spec:
  project: default
  source:
    repoURL: ${TEST_REPO_URL}
    targetRevision: main
    path: bootstrap
  destination:
    server: https://kubernetes.default.svc
    namespace: argocd
  syncPolicy:
    automated: {}
    retry:
      limit: 10
      backoff: {duration: 5s, factor: 2, maxDuration: 3m}
EOF

# ---------------------------------------------------------------- phase 1
EXPECTED_APPS="$(printf '%s\n' \
  dev-shared-argocd \
  dev-shared-aws-load-balancer-controller \
  dev-shared-backend \
  dev-shared-external-secrets \
  dev-shared-fluent-bit \
  dev-shared-karpenter \
  dev-shared-karpenter-config \
  dev-shared-keda \
  dev-shared-kyverno \
  dev-shared-kyverno-policies \
  dev-shared-kube-prometheus-stack \
  dev-shared-reloader \
  dev-shared-web \
  root | sort)"
EXPECTED_APPS="$(printf '%s\n%s\n' "$EXPECTED_APPS" argocd-config | sort)"

apps() { kubectl -n argocd get applications -o name | sed 's#.*/##' | sort; }
app_json() { kubectl -n argocd get application "$1" -o json 2>/dev/null || echo '{}'; }

log "phase 1: waiting up to ${PHASE1_TIMEOUT}s for the generated Applications"
deadline=$((SECONDS + PHASE1_TIMEOUT))
while [[ "$(apps)" != "$EXPECTED_APPS" && $SECONDS -lt $deadline ]]; do sleep 5; done
# let the ApplicationSets settle so that extra (unexpected) Applications would show up too
sleep 10

log "phase 1 assertions"
ACTUAL_APPS="$(apps)"
expect "Applications are exactly: $(echo $EXPECTED_APPS)" "$EXPECTED_APPS" "$ACTUAL_APPS"
if grep -q 'dev-green' <<<"$ACTUAL_APPS"; then fail "no Applications for dev-green (no cluster secret)"; else pass "no Applications for dev-green (no cluster secret)"; fi

# envs/prod/ is a stub: no cluster secret has the label env=prod.
expect "the test repository has envs/prod/apps/backend/release.yaml" "yes" \
  "$([[ -f "$WORK/repo/envs/prod/apps/backend/release.yaml" ]] && echo yes || echo no)"
expect "no Application reads envs/prod/" "" "$(kubectl -n argocd get applications -o json |
  jq -r '.items[] | select(.spec | tostring | contains("envs/prod/")) | .metadata.name' | sort | tr '\n' ' ')"

if grep -qx 'dev-shared-not-enabled' <<<"$ACTUAL_APPS"; then
  fail "no Applications for stack add-ons without envs/dev/addons/<addon>/"
else
  pass "no Applications for stack add-ons without envs/dev/addons/<addon>/"
fi

ESO="$(app_json dev-shared-external-secrets)"
expect "dev-shared-external-secrets targetRevision = stack version" "$EXTERNAL_SECRETS_VERSION" \
  "$(jq -r '.spec.sources[0].targetRevision' <<<"$ESO")"

ARGO="$(app_json dev-shared-argocd)"
expect "dev-shared-argocd targetRevision = stack version" "$ARGOCD_VERSION" \
  "$(jq -r '.spec.sources[0].targetRevision' <<<"$ARGO")"
expect "dev-shared-argocd releaseName" "argocd" "$(jq -r '.spec.sources[0].helm.releaseName' <<<"$ARGO")"
expect "dev-shared-argocd prune is not true" "false" \
  "$(jq -r 'if .spec then .spec.syncPolicy.automated.prune == true else "missing" end' <<<"$ARGO")"

KEDA="$(app_json dev-shared-keda)"
expect "dev-shared-keda targetRevision = cluster override" "9.9.9-test" \
  "$(jq -r '.spec.sources[0].targetRevision' <<<"$KEDA")"
expect "dev-shared-keda valueFiles" \
  '["$values/addons/keda/values.yaml","$values/envs/dev/addons/keda/values.yaml","$values/envs/dev/clusters/dev-shared/addons/keda/values.yaml"]' \
  "$(jq -c '.spec.sources[0].helm.valueFiles' <<<"$KEDA")"

BACKEND="$(app_json dev-shared-backend)"
expect "apps project permits only Namespace as cluster resource" '[{"group":"","kind":"Namespace"}]' \
  "$(kubectl -n argocd get appproject apps -o json | jq -c '.spec.clusterResourceWhitelist')"
PSS='.spec.syncPolicy.managedNamespaceMetadata.labels["pod-security.kubernetes.io/enforce"]'
expect "dev-shared-external-secrets Pod Security enforce" "baseline" "$(jq -r "$PSS" <<<"$ESO")"
expect "dev-shared-backend Pod Security enforce" "restricted" "$(jq -r "$PSS" <<<"$BACKEND")"
LBC="$(app_json dev-shared-aws-load-balancer-controller)"
expect "dev-shared-aws-load-balancer-controller valuesObject.vpcId = cluster secret vpc_id" "vpc-0123456789abcdef0" \
  "$(jq -r '.spec.sources[0].helm.valuesObject.vpcId' <<<"$LBC")"
expect "dev-shared-aws-load-balancer-controller valuesObject" \
  '{"clusterName":"dev-shared","region":"us-east-1","vpcId":"vpc-0123456789abcdef0"}' \
  "$(jq -c '.spec.sources[0].helm.valuesObject' <<<"$LBC")"
KARPENTER="$(app_json dev-shared-karpenter)"
expect "dev-shared-karpenter valuesObject" \
  '{"controller":{"env":[{"name":"AWS_REGION","value":"us-east-1"}]},"settings":{"clusterName":"dev-shared","interruptionQueue":"dev-shared-karpenter"}}' \
  "$(jq -c '.spec.sources[0].helm.valuesObject' <<<"$KARPENTER")"
FLUENT_BIT="$(app_json dev-shared-fluent-bit)"
expect "dev-shared-fluent-bit valuesObject" '{"clusterName":"dev-shared","region":"us-east-1"}' \
  "$(jq -c '.spec.sources[0].helm.valuesObject' <<<"$FLUENT_BIT")"
expect "dev-shared-fluent-bit Pod Security enforce" "privileged" "$(jq -r "$PSS" <<<"$FLUENT_BIT")"
KPS="$(app_json dev-shared-kube-prometheus-stack)"
expect "dev-shared-kube-prometheus-stack valuesObject" \
  '{"prometheus":{"prometheusSpec":{"externalLabels":{"cluster":"dev-shared"}}}}' \
  "$(jq -c '.spec.sources[0].helm.valuesObject' <<<"$KPS")"
expect "dev-shared-kube-prometheus-stack Pod Security enforce" "privileged" "$(jq -r "$PSS" <<<"$KPS")"
expect "dev-shared-kube-prometheus-stack additionalResources source" "addons/kube-prometheus-stack/manifests" \
  "$(jq -r '.spec.sources[2].path' <<<"$KPS")"
expect "dev-shared-fluent-bit has no additionalResources source" "2" "$(jq '.spec.sources | length' <<<"$FLUENT_BIT")"
KARPENTER_CONFIG="$(app_json dev-shared-karpenter-config)"
expect "dev-shared-karpenter-config valuesObject" \
  '{"clusterName":"dev-shared","nodeRole":"dev-shared-karpenter-node"}' \
  "$(jq -c '.spec.sources[0].helm.valuesObject' <<<"$KARPENTER_CONFIG")"

CONFIG="$(app_json argocd-config)"
expect "argocd-config sync wave" "-2" "$(jq -r '.metadata.annotations["argocd.argoproj.io/sync-wave"]' <<<"$CONFIG")"
expect "argocd-config source" "bootstrap/argocd-config" "$(jq -r '.spec.source.path' <<<"$CONFIG")"
expect "argocd-config repoURL" "$TEST_REPO_URL" "$(jq -r '.spec.source.repoURL' <<<"$CONFIG")"
expect "argocd-config destination" "https://kubernetes.default.svc argocd" \
  "$(jq -r '.spec.destination | "\(.server) \(.namespace)"' <<<"$CONFIG")"

# AppProject permissions: ArgoCD reports a violation as InvalidSpecError on the Application
# (repo, destination or resource not allowed). The `bogus` Application is never generated, so no exceptions.
expect "no Application has InvalidSpecError" "" "$(kubectl -n argocd get applications -o json |
  jq -r '.items[] | select(any(.status.conditions[]?; .type == "InvalidSpecError")) | .metadata.name' | sort | tr '\n' ' ')"
for a in dev-shared-argocd dev-shared-aws-load-balancer-controller dev-shared-external-secrets dev-shared-fluent-bit dev-shared-karpenter dev-shared-karpenter-config dev-shared-keda dev-shared-kube-prometheus-stack dev-shared-kyverno dev-shared-kyverno-policies dev-shared-reloader argocd-config; do
  expect "$a project" "platform" "$(app_json "$a" | jq -r '.spec.project')"
done
expect "dev-shared-backend project" "apps" "$(jq -r '.spec.project' <<<"$BACKEND")"

DEPLOY_STATUS='.metadata.annotations["notifications.argoproj.io/subscribe.on-deploy-status.github"] // "unset"'
expect "dev-shared-backend subscribes the service github to on-deploy-status" "" "$(jq -r "$DEPLOY_STATUS" <<<"$BACKEND")"
expect "dev-shared-web subscribes the service github to on-deploy-status" "" "$(app_json dev-shared-web | jq -r "$DEPLOY_STATUS")"
expect "only the Applications of the ApplicationSet apps subscribe the service github" "dev-shared-backend dev-shared-web " \
  "$(kubectl -n argocd get applications -o json |
    jq -r '.items[] | select(.metadata.annotations // {} | keys | any(test("^notifications\\.argoproj\\.io/subscribe\\..*\\.github$"))) | .metadata.name' | sort | tr '\n' ' ')"

expect "dev-shared-backend repoURL" "000000000000.dkr.ecr.us-east-1.amazonaws.com/charts" \
  "$(jq -r '.spec.sources[0].repoURL' <<<"$BACKEND")"
expect "dev-shared-backend targetRevision" "0.1.0" "$(jq -r '.spec.sources[0].targetRevision' <<<"$BACKEND")"
expect "dev-shared-backend image.digest parameter" "sha256:$(printf 'a%.0s' {1..64})" \
  "$(jq -r '.spec.sources[0].helm.parameters[]? | select(.name == "image.digest") | .value' <<<"$BACKEND")"
param() { jq -r --arg n "$1" '.spec.sources[0].helm.parameters[]? | select(.name == $n) | .value' <<<"$BACKEND"; }
expect "dev-shared-backend valueFiles" \
  '["$values/envs/dev/apps/backend/values.yaml","$values/envs/dev/clusters/dev-shared/apps/backend/values.yaml"]' \
  "$(jq -c '.spec.sources[0].helm.valueFiles' <<<"$BACKEND")"
expect "dev-shared-backend migrations.image.digest parameter" "sha256:$(printf 'b%.0s' {1..64})" "$(param migrations.image.digest)"
expect "dev-shared-backend global.ecrRegistry parameter" "000000000000.dkr.ecr.us-east-1.amazonaws.com" "$(param global.ecrRegistry)"
expect "dev-shared-backend global.clusterName parameter" "dev-shared" "$(param global.clusterName)"
expect "dev-shared-backend targetGroupBinding.targetGroupARN parameter = cluster secret annotation" \
  "arn:aws:elasticloadbalancing:us-east-1:000000000000:targetgroup/dev-shared-backend/0123456789abcdef" \
  "$(param targetGroupBinding.targetGroupARN)"

# a second cluster with its own annotation: the parameter must come from the cluster of the Application
log "cluster secret dev-green"
kubectl apply -f - <<'EOF2'
apiVersion: v1
kind: Secret
metadata:
  name: dev-green
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: cluster
    env: dev
    cluster: dev-green
    region: us-east-1
  annotations:
    aws_account_id: "000000000000"
    vpc_id: vpc-0123456789abcdef1
    karpenter_node_role: dev-green-karpenter-node
    karpenter_interruption_queue: dev-green-karpenter
    target_group_arn.backend: arn:aws:elasticloadbalancing:us-east-1:000000000000:targetgroup/dev-green-backend/fedcba9876543210
type: Opaque
stringData:
  name: dev-green
  server: https://kubernetes.default.svc
  config: '{"tlsClientConfig":{"insecure":false}}'
EOF2
deadline=$((SECONDS + PHASE1_TIMEOUT))
until [[ "$(app_json dev-green-backend | jq -r '.metadata.name // empty')" == "dev-green-backend" || $SECONDS -ge $deadline ]]; do sleep 5; done
expect "dev-green-backend targetGroupBinding.targetGroupARN parameter = its own cluster secret annotation" \
  "arn:aws:elasticloadbalancing:us-east-1:000000000000:targetgroup/dev-green-backend/fedcba9876543210" \
  "$(app_json dev-green-backend | jq -r '.spec.sources[0].helm.parameters[]? | select(.name == "targetGroupBinding.targetGroupARN") | .value')"

WEB="$(app_json dev-shared-web)"
expect "dev-shared-web (release without migrations) migrations.image.digest parameter has no value" "unset" \
  "$(jq -r '.spec.sources[0].helm.parameters[]? | select(.name == "migrations.image.digest") | .value // "unset"' <<<"$WEB")"
expect "dev-shared-web (no target_group_arn.web annotation) targetGroupBinding.targetGroupARN parameter is empty" "" \
  "$(jq -r '.spec.sources[0].helm.parameters[]? | select(.name == "targetGroupBinding.targetGroupARN") | .value // ""' <<<"$WEB")"

RENDERED_BACKEND="$("$ROOT/scripts/render-app.sh" dev dev-shared backend)"
expect "dev-shared backend renders a TargetGroupBinding and no Ingress" "TargetGroupBinding" \
  "$(yq -N 'select(.kind == "TargetGroupBinding" or .kind == "Ingress") | .kind' <<<"$RENDERED_BACKEND")"
if "$ROOT/scripts/render-app.sh" dev dev-shared backend |
  kubeconform -strict -summary -skip CustomResourceDefinition -schema-location default \
    -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/d2e317b7e8745be8edec578f8fab731be1a4a345/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json'; then
  pass "dev-shared backend renders and passes kubeconform"
else
  fail "dev-shared backend renders and passes kubeconform"
fi

# ---------------------------------------------------------------- phase 2
log "phase 2: enable add-on 'bogus' that is not in the stack"
mkdir -p "$WORK/repo/envs/dev/addons/bogus"
echo '{}' >"$WORK/repo/envs/dev/addons/bogus/values.yaml"
git -C "$WORK/repo" add -A
git -C "$WORK/repo" -c user.name=test -c user.email=test@example.invalid commit -q -m "enable bogus add-on"
publish_repo
# no webhook in the test: ask the controller to re-read Git now instead of waiting for the poll interval
kubectl -n argocd annotate applicationset addons argocd.argoproj.io/application-set-refresh=true --overwrite

addons_error() {
  kubectl -n argocd get applicationset addons -o json |
    jq -r '.status.conditions[]? | select(.type == "ErrorOccurred" and .status == "True") | .message'
}
log "phase 2: waiting up to ${PHASE2_TIMEOUT}s for ErrorOccurred on ApplicationSet addons"
deadline=$((SECONDS + PHASE2_TIMEOUT))
# capture first: `grep -q` closing the pipe early would SIGPIPE addons_error under pipefail
MSG=""
while [[ $SECONDS -lt $deadline ]]; do
  MSG="$(addons_error || true)"
  grep -q bogus <<<"$MSG" && break
  sleep 5
done

log "phase 2 assertions"
if grep -q bogus <<<"$MSG"; then pass "ApplicationSet addons: ErrorOccurred=True mentions bogus ($MSG)"; else fail "ApplicationSet addons: ErrorOccurred=True mentions bogus (got: '${MSG}')"; fi
# give the controller time to (wrongly) delete phase 1 Applications before asserting they survive
sleep 10
expect "all phase 1 Applications are still present" "$EXPECTED_APPS" "$(apps | grep -v '^dev-green-' || true)"

echo
if [[ $FAILURES -gt 0 ]]; then
  echo "test-appsets: $FAILURES assertion(s) FAILED"
  exit 1
fi
echo "test-appsets: all assertions passed"
