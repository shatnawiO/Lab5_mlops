# Reflection notes (Checkpoint 6)

Talking points for the reflection. The rubric gives full marks for **why, plus a trade-off or a failure case**.
Pick three or four and say them in your own words; do not read them out.

## 1. GitOps: Git is the only way in
- **Why:** CI has no access to the cluster: it only commits a new tag. Argo CD pulls. A leaked CI secret cannot
  change production directly, and every change (including a rollback) is a commit with an author and a diff.
- **Failure case I hit on purpose:** `kubectl rollout undo` fixes the bad version in seconds, but Git still says
  "bad", so Argo CD with `selfHeal` puts the bad version straight back. With GitOps the rollback must be a
  `git revert`, which is slower (push, then sync, up to ~3 minutes unless you refresh).
- **Trade-off:** the bot commits to `main`, so the history fills with `deploy:` commits and `main` cannot be fully
  locked to humans-only. Larger teams keep manifests in a separate config repo, or use Argo CD Image Updater.

## 2. Probes and the rolling update protected users from the bad version
- **Why:** with `maxUnavailable: 0`, Kubernetes only removes an old pod after a new pod passes its readiness probe.
  The bad pods never became Ready, so traffic stayed on the old pods: no outage, only a stuck rollout.
- **Limit:** probes only catch a version that cannot *start*. My chaos version (30 % errors) passed every probe,
  rolled out completely and hurt users. Only the SLO alert caught it. Probes protect availability, not correctness;
  that needs metrics, alerts, and ideally a canary (Argo Rollouts) that checks error rate before going to 100 %.
- **Trade-off:** `/health` does not test the model. A deeper readiness check (a real prediction) would catch more,
  but if it depends on something shared, one failure can mark every pod unready at once.

## 3. Requests, limits and the HPA
- **Why:** the HPA measures CPU as a percentage of the *request* (100m). A small request makes it scale early,
  which is good for the demo, but the scheduler also packs pods by request, so a request far below real use
  overcommits the node.
- **Failure case:** the CPU *limit* (500m) throttles a pod under load, so latency rises *before* the HPA reacts
  (metrics-server reports every ~15 s, plus pod start time). That is the latency bump on the dashboard during the
  ramp. The fix is headroom: a lower target or a higher `minReplicas`, which costs more.
- I left `replicas` out of the Deployment on purpose: otherwise Argo CD and the HPA fight over it.

## 4. The SLO and the alert
- **Why burn rate and not "error rate > 1 %":** a fixed threshold either pages on every blip or misses a slow leak.
  Burn rate ties the alert to the budget: page only when the month's budget is really at risk.
- **Trade-off:** one SLO on availability ignores latency and *model quality*. A model that returns 200 OK with a
  wrong answer is "available": the SLO cannot see that. That is why the drift report exists.

## 5. Drift
- **Why:** in production there are no labels at prediction time, so we cannot measure accuracy live. Input drift
  and prediction drift are the early warning.
- **Result:** with the deliberate shift, Evidently flagged all 6 columns (p-values from 1e-25 to 1e-91); the mean
  predicted churn probability jumped from 0.30 to 0.70 (prediction drift).
- **Failure case:** drift is not the same as harm. A price rise drifts `monthly_charges` but the model may still be
  right. And tests flag noise: in the `--no-shift` control run (two random samples of the *same* data) Evidently
  still flagged `internet_service` as drifted (chi-square p = 0.016). With 6 columns at a 0.05 threshold, about one
  false alarm per run is expected. The dataset-level verdict (drift only if ≥ 50 % of columns drift: 1 of 6 here)
  filters that out. Drift should trigger a look, and a retrain only with new labels.

## 6. Security context
- **Why:** non-root, read-only root filesystem, no capabilities, no service-account token: if someone exploits
  the API they cannot install tools, write to disk or talk to the Kubernetes API. The `restricted` namespace label
  makes the API server *enforce* it, so a future manifest cannot quietly drop it.
- **Trade-off:** read-only root broke nothing here, but libraries that write to the home folder or cache files need
  an explicit `emptyDir`, which is extra work for each new dependency.

## 7. Cost
- On AKS this is about $205/month and the platform (Prometheus, Grafana, Argo CD) costs about as much as the app.
  For one small model, Container Apps (Lab 3) is cheaper because it scales to zero; Kubernetes pays off when many
  services share the platform.
