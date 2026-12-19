# SLO: churn API availability

| | |
|---|---|
| **Service** | `churn-api` (namespace `churn`), the `POST /predict` endpoint |
| **SLI** | share of `/predict` requests that do **not** return a 5xx status, measured at the service from `http_requests_total` |
| **SLO** | **99.5 %** of `/predict` requests succeed, over a rolling **28 days** |
| **Error budget** | 0.5 % of requests, about 3 h 22 min of full outage in 28 days |
| **Implemented in** | [`deploy/slo-rules.yaml`](deploy/slo-rules.yaml) (PrometheusRule: recording rules + 2 alerts), synced by Argo CD |
| **Shown on** | Grafana dashboard "Churn API (AI381 Lab 5)", panel 3 (error rate) and the SLO panel (availability and burn rate) |

## SLI query

```promql
(sum(rate(http_requests_total{namespace="churn",path="/predict",status=~"5.."}[1h])) or vector(0))
/
sum(rate(http_requests_total{namespace="churn",path="/predict"}[1h]))
```

Recorded as `slo:churn_predict_errors:ratio_rate5m`, `…_rate30m`, `…_rate1h` and `…_rate6h`.

**What counts as bad:** 5xx only. A 422 (invalid input) is the caller's mistake and does not spend our budget.
**Not covered:** `/health` (it is mostly probe traffic) and latency. Latency has its own target in the load test
(p95 < 250 ms, see `loadtest/k6-predict.js`), but I chose one SLO, on availability, because a wrong or missing
prediction costs the business more than a slow one.

## Alerts (multi-window burn rate)

Burn rate = how fast the budget is being spent, compared with spending it evenly over 28 days (1 = on schedule).

| Alert | Fires when | `for` | Severity | Meaning |
|---|---|---|---|---|
| `ChurnApiErrorBudgetFastBurn` | error ratio > 14.4 × 0.5 % = **7.2 %** over **1 h** *and* over **5 min** | 2 min | page | about 2 % of the 28-day budget gone in 1 hour; at this rate it is all gone in under 2 days |
| `ChurnApiErrorBudgetSlowBurn` | error ratio > 6 × 0.5 % = **3 %** over **6 h** *and* over **30 min** | 15 min | ticket | about 5 % of the budget gone in 6 hours |

Why two windows: the long window proves the problem is real (one bad minute does not page anyone), the short
window proves it is still happening (the alert clears soon after the fix instead of an hour later).

**Trade-off:** a steady 4 % error rate never pages; only the slow-burn ticket catches it, hours later. A steady
2 % fires nothing at all, although it spends the budget 4× too fast; the budget report (or the burn-rate panel)
is what catches that. This is on purpose: paging on every blip burns out the on-call person, and a page that is
often ignored is worse than no page.

## How the alert was tested

`bash scripts/chaos.sh on 0.3` commits `CHAOS_ERROR_RATE=0.3` to `deploy/`; Argo CD syncs it and 30 % of `/predict`
calls return 500 (burn rate 60×). With the k6 load test running, `ChurnApiErrorBudgetFastBurn` goes
inactive → pending → firing in Prometheus (`/alerts`) and appears in Alertmanager after about 2–3 minutes.
`bash scripts/chaos.sh off` reverts it and the alert resolves.

## Runbook

1. Open the dashboard: is it all pods or one pod? Did it start with a deploy?
2. Argo CD → `churn-api` → History: what was the last sync, which commit?
3. If a deploy caused it: `bash scripts/rollback.sh <commit>` (a `git revert`; Argo CD syncs the last good state).
4. If not: `kubectl -n churn logs deploy/churn-api`, `kubectl -n churn describe pods`, check the node and the model files.

## Limits of this setup (minikube)

Prometheus keeps 2 days of data (`monitoring/values.yaml`), so the 28-day budget cannot be computed here; the
alerts only need 6 hours. On AKS I would give Prometheus a persistent volume, or use Azure Monitor managed
Prometheus, to keep 28+ days.
