#!/usr/bin/env bash
# Checkpoint 4: make the SLO alert fire. A share of /predict calls returns 500 (fault injection),
# switched on through Git so it is visible, reviewable and revertible.
#   bash scripts/chaos.sh on [rate]   # default rate 0.3 = 30% errors = burn rate 60x (alert at 14.4x)
#   bash scripts/chaos.sh off
set -euo pipefail
cd "$(dirname "$0")/.."

case "${1:-}" in
  on)  RATE="${2:-0.3}" ;;
  off) RATE="0" ;;
  *)   echo "usage: chaos.sh on [rate] | off"; exit 1 ;;
esac

sed -i -E "s#\{name: CHAOS_ERROR_RATE, value: \"[0-9.]+\"\}#{name: CHAOS_ERROR_RATE, value: \"${RATE}\"}#" deploy/deployment.yaml
grep -n "CHAOS_ERROR_RATE" deploy/deployment.yaml

git add deploy/deployment.yaml
git diff --cached --quiet && { echo "CHAOS_ERROR_RATE is already ${RATE}"; exit 0; }
git commit -m "chaos: CHAOS_ERROR_RATE=${RATE} (SLO alert demo)"
git push
bash scripts/argocd-refresh.sh

if [ "$RATE" != "0" ]; then
  cat <<'EOF'

Keep traffic flowing (k6 run loadtest/k6-predict.js), then watch:
  Grafana panel 3 (error rate) and the SLO panel (burn rate)
  Prometheus  http://localhost:9090/alerts  ChurnApiErrorBudgetFastBurn: inactive -> pending -> firing (about 2-3 min)
  Alertmanager http://localhost:9093
Then: bash scripts/chaos.sh off
EOF
fi
