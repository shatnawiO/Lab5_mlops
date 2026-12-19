#!/usr/bin/env bash
# Checkpoint 2: the GitOps rollback is `git revert` of the bad commit. Git history keeps both the
# mistake and the fix, and Argo CD syncs the cluster back to the last good state.
#   bash scripts/rollback.sh            # reverts the commit made by scripts/bad-rollout.sh
#   bash scripts/rollback.sh <commit>   # reverts any commit
set -euo pipefail
cd "$(dirname "$0")/.."

BAD="${1:-$(git log --grep='BAD on purpose' -1 --format=%H)}"
[ -n "$BAD" ] || { echo "no bad commit found; pass one: bash scripts/rollback.sh <commit>"; exit 1; }
git log -1 --oneline "$BAD"

git pull --rebase
git revert --no-edit "$BAD"
git push
bash scripts/argocd-refresh.sh

cat <<'EOF'

Now show:
  kubectl -n churn rollout status deploy/churn-api   # successfully rolled out
  kubectl -n churn get pods                          # all Running 1/1, no CrashLoopBackOff
  kubectl -n churn rollout history deploy/churn-api  # a new revision with the good template
  Argo CD UI: Synced and Healthy, history shows the revert commit

Why not `kubectl rollout undo`? It works in seconds, but Git still says "bad", so Argo CD (selfHeal)
puts the bad version straight back. With GitOps, the rollback must be a commit too.
EOF
