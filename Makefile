# datreeio/CRDs-catalog pinned to a commit (schemas for AppProject, ApplicationSet, Application, ESO resources)
CRDS_CATALOG_SHA := d2e317b7e8745be8edec578f8fab731be1a4a345
CRDS_CATALOG     := https://raw.githubusercontent.com/datreeio/CRDs-catalog/$(CRDS_CATALOG_SHA)/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json
KUBECONFORM      := kubeconform -strict -summary -schema-location default -schema-location '$(CRDS_CATALOG)'

RENDERED ?= .tmp/rendered

.PHONY: validate render test-appsets

## validate: schema-check bootstrap/ and every rendered add-on and app, check stack versions and dashboards, forbid Secrets in Git
validate: render
	jq -e '.uid and .title and .panels' addons/*/manifests/dashboards/*.json >/dev/null
	$(KUBECONFORM) bootstrap/
	$(KUBECONFORM) -skip CustomResourceDefinition $(RENDERED)
	yq -e '.addons | to_entries | all_c(.value.version != null and .value.version != "")' stacks/*.yaml
	! grep -rlE '^kind:\s*Secret\s*$$' --include='*.yaml' $(wildcard bootstrap addons envs stacks)

## render: render every add-on and app of every cluster into $(RENDERED)/<env>/<cluster>/
render:
	rm -rf $(RENDERED)
	scripts/render-all.sh $(RENDERED)

## test-appsets: kind-based acceptance test of bootstrap/ (KEEP_CLUSTER=1 keeps the cluster)
test-appsets:
	tests/appset/run.sh
