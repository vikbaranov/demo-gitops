# datreeio/CRDs-catalog pinned to a commit (schemas for AppProject, ApplicationSet, Application, ESO resources)
CRDS_CATALOG_SHA := d2e317b7e8745be8edec578f8fab731be1a4a345
CRDS_CATALOG     := https://raw.githubusercontent.com/datreeio/CRDs-catalog/$(CRDS_CATALOG_SHA)/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json
KUBECONFORM      := kubeconform -strict -summary -schema-location default -schema-location '$(CRDS_CATALOG)'

RENDERED ?= .tmp/rendered
RULES    ?= .tmp/rules

PROMETHEUS_IMAGE := prom/prometheus:v3.17.0@sha256:a6f2ddb4d32d78318cb4b13444db5bc15121785be19b74599ae1067a9a20761c
PROMTOOL         := docker run --rm -v "$(CURDIR)/$(RULES):/rules" -w /rules --entrypoint promtool $(PROMETHEUS_IMAGE)

.PHONY: validate render test-rules test-appsets

## validate: schema-check bootstrap/ and every rendered add-on and app, check stack versions and dashboards, forbid Secrets in Git
validate: render
	jq -e '.uid and .title and .panels' addons/*/manifests/dashboards/*.json >/dev/null
	$(KUBECONFORM) bootstrap/
	$(KUBECONFORM) -skip CustomResourceDefinition $(RENDERED)
	yq -e '.addons | to_entries | all_c(.value.version != null and .value.version != "")' stacks/*.yaml
	! grep -rlE '^kind:\s*Secret\s*$$' --include='*.yaml' $(wildcard bootstrap addons envs stacks)

## render: render every add-on and app of every cluster into $(RENDERED)/<env>/<cluster>/; keeps no output if a render fails
render:
	rm -rf $(RENDERED)
	scripts/render-all.sh $(RENDERED) || { rm -rf $(RENDERED); exit 1; }

## test-rules: promtool check and unit tests (tests/rules/) of the add-on PrometheusRules; needs docker
test-rules:
	rm -rf $(RULES)
	mkdir -p $(RULES)
	for f in addons/*/manifests/prometheusrule-*.yaml; do yq '.spec' "$$f" >$(RULES)/$${f##*/prometheusrule-}; done
	cp tests/rules/*.test.yaml $(RULES)/
	$(PROMTOOL) check rules $$(ls $(RULES) | grep -v '\.test\.yaml$$')
	$(PROMTOOL) test rules $$(ls $(RULES) | grep '\.test\.yaml$$')

## test-appsets: kind-based acceptance test of bootstrap/ (KEEP_CLUSTER=1 keeps the cluster)
test-appsets:
	tests/appset/run.sh
