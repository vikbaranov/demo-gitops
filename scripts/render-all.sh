#!/usr/bin/env bash
# Render every add-on and application of every cluster into <out>/<env>/<cluster>/<name>.yaml.
#
#   scripts/render-all.sh <out>
set -euo pipefail

[[ $# -eq 1 ]] || { echo "usage: $0 <out>" >&2; exit 2; }
OUT=$1
cd "$(dirname "${BASH_SOURCE[0]}")/.."

for cluster_dir in envs/*/clusters/*/; do
  env=$(basename "$(dirname "$(dirname "$cluster_dir")")")
  cluster=$(basename "$cluster_dir")
  mkdir -p "$OUT/$env/$cluster"

  for dir in envs/"$env"/addons/*/; do
    name=$(basename "$dir")
    echo "==> $env/$cluster/$name" >&2
    scripts/render-addon.sh "$env" "$cluster" "$name" >"$OUT/$env/$cluster/$name.yaml"
  done

  for dir in envs/"$env"/apps/*/; do
    name=$(basename "$dir")
    echo "==> $env/$cluster/$name" >&2
    scripts/render-app.sh "$env" "$cluster" "$name" >"$OUT/$env/$cluster/$name.yaml"
  done
done
