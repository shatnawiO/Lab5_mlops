#!/usr/bin/env bash
# Put your GitHub repository into the manifests (run once, then commit).
#   Usage: bash scripts/configure-repo.sh <github-user>/<repo>
set -euo pipefail
REPO="${1:?usage: configure-repo.sh <github-user>/<repo>}"
LOWER="${REPO,,}"   # GHCR image names must be lower case
cd "$(dirname "$0")/.."

sed -i "s#https://github.com/your-github-user/your-repo.git#https://github.com/${REPO}.git#" argocd/application.yaml
sed -i "s#ghcr.io/your-github-user/your-repo#ghcr.io/${LOWER}#" deploy/kustomization.yaml
sed -i "s#https://github.com/your-github-user/your-repo/#https://github.com/${REPO}/#g" deploy/slo-rules.yaml

grep -n "repoURL" argocd/application.yaml
grep -n "newName" deploy/kustomization.yaml
echo "Done. Commit these changes and push to main: CI will build the image and set newTag."
