#!/usr/bin/env bash
# Argo CD polls Git every ~3 minutes. For the video, ask it to look now.
set -euo pipefail
kubectl -n argocd annotate application churn-api argocd.argoproj.io/refresh=normal --overwrite >/dev/null
echo "Argo CD asked to refresh churn-api. Watch it: kubectl -n argocd get application churn-api -w"
