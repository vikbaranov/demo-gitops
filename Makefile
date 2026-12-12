# datreeio/CRDs-catalog pinned to a commit (schemas for AppProject, ApplicationSet, Application, ESO resources)
CRDS_CATALOG_SHA := d2e317b7e8745be8edec578f8fab731be1a4a345
CRDS_CATALOG     := https://raw.githubusercontent.com/datreeio/CRDs-catalog/$(CRDS_CATALOG_SHA)/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json

SHELL := bash

.PHONY: validate validate-addons validate-apps test-appsets

ENV     ?= dev
CLUSTER ?= dev-shared

## validate: schema-check bootstrap/, check that every stack pins every add-on version, forbid Secrets in Git
validate:
	kubeconform -strict -summary -schema-location default -schema-location '$(CRDS_CATALOG)' bootstrap/
	yq -e '.addons | to_entries | all_c(.value.version != null and .value.version != "")' stacks/*.yaml
	! grep -rlE '^kind:\s*Secret\s*$$' --include='*.yaml' $(wildcard bootstrap addons envs stacks)

## validate-addons: render every add-on enabled in envs/$(ENV) for $(CLUSTER) and schema-check the manifests
validate-addons:
	@set -euo pipefail; \
	for dir in envs/$(ENV)/addons/*/; do \
	  addon=$$(basename "$$dir"); \
	  echo "==> $$addon"; \
	  scripts/render-addon.sh $(ENV) $(CLUSTER) "$$addon" | \
	    kubeconform -strict -summary -skip CustomResourceDefinition -schema-location default -schema-location '$(CRDS_CATALOG)'; \
	done

## validate-apps: render every application released in envs/$(ENV) for $(CLUSTER) and schema-check the manifests
validate-apps:
	@set -euo pipefail; \
	for dir in envs/$(ENV)/apps/*/; do \
	  app=$$(basename "$$dir"); \
	  echo "==> $$app"; \
	  scripts/render-app.sh $(ENV) $(CLUSTER) "$$app" | \
	    kubeconform -strict -summary -skip CustomResourceDefinition -schema-location default -schema-location '$(CRDS_CATALOG)'; \
	done

## test-appsets: kind-based acceptance test of bootstrap/ (KEEP_CLUSTER=1 keeps the cluster)
test-appsets:
	tests/appset/run.sh
