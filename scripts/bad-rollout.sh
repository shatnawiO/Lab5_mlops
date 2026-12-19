#!/usr/bin/env bash
# Checkpoint 2: roll out a BAD version on purpose, through Git like any other change.
# The new pods look for the model in a folder that does not exist, crash on start and never become Ready.
# Because maxUnavailable is 0, the old pods keep serving: users see no outage.
#   bash scripts/bad-rollout.sh
set -euo pipefail
cd "$(dirname "$0")/.."

grep -q '{name: MODEL_DIR, value: /app/models}' deploy/deployment.yaml \
  || { echo "deploy/deployment.yaml is already bad (or was edited by hand)"; exit 1; }
sed -i 's#{name: MODEL_DIR, value: /app/models}#{name: MODEL_DIR, value: /app/models-v2}#' deploy/deployment.yaml

git add deploy/deployment.yaml
git commit -m "deploy: read the model from /app/models-v2 (BAD on purpose: that folder does not exist)"
git push
bash scripts/argocd-refresh.sh

cat <<'EOF'

Now show:
  kubectl -n churn get pods -w                      # new pod: CrashLoopBackOff, old pods still Running 1/1
  kubectl -n churn rollout status deploy/churn-api  # waits, then "exceeded its progress deadline"
  kubectl -n churn logs deploy/churn-api --tail=5   # FileNotFoundError: /app/models-v2/model.joblib
  curl -s localhost:8080/health                     # still answers: the old version serves
  Argo CD UI: churn-api is Synced but Degraded
Then roll back:  bash scripts/rollback.sh
EOF
