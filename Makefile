# datreeio/CRDs-catalog pinned to a commit (schemas for AppProject, ApplicationSet, Application, ESO resources)
CRDS_CATALOG_SHA := d2e317b7e8745be8edec578f8fab731be1a4a345
CRDS_CATALOG     := https://raw.githubusercontent.com/datreeio/CRDs-catalog/$(CRDS_CATALOG_SHA)/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json

.PHONY: validate test-appsets

## validate: schema-check bootstrap/, check that every stack pins every add-on version, forbid Secrets in Git
validate:
	kubeconform -strict -summary -schema-location default -schema-location '$(CRDS_CATALOG)' bootstrap/
	yq -e '.addons | to_entries | all_c(.value.version != null and .value.version != "")' stacks/*.yaml
	! grep -rlE '^kind:\s*Secret\s*$$' --include='*.yaml' $(wildcard bootstrap addons envs stacks)

## test-appsets: kind-based acceptance test of bootstrap/ (KEEP_CLUSTER=1 keeps the cluster)
test-appsets:
	tests/appset/run.sh
