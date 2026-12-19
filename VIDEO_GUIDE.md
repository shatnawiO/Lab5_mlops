# Video guide (5–8 minutes)

A shot list for the recording. **Say each checkpoint label aloud** and keep each result on screen for at least
5 seconds. Webcam picture-in-picture the whole time; terminal font 14 pt or larger; MP4, 720p.
File name: `StudentID_FirstName_LastName_Lab5.mp4` (your name as in the JUST system, no spaces).

## Before you press record (not on video)

- [ ] Cluster up, all pods Running: `kubectl get pods -A`
- [ ] `bash scripts/port-forwards.sh` running in its own terminal
- [ ] Browser tabs open: e-learning profile page, GitHub repo (Actions tab), Argo CD, Grafana dashboard
      (time range "Last 15 minutes"), Prometheus `/alerts`
- [ ] A small, harmless code change ready to commit (e.g. the API title in `src/app/main.py`)
- [ ] `drift/report/drift_report.html` generated and open in a tab; `COST.md` open in the editor
- [ ] Terminals: (1) commands, (2) `kubectl -n churn get hpa churn-api -w`, (3) `kubectl -n churn get pods -w`

Tip: CI takes a few minutes. Push the Checkpoint 2 commit **just before** you start recording and show the pipeline
running/finished, or pause the recording while it runs and say so.

## Shot list

| Time | Checkpoint | What to show and say |
|---|---|---|
| 0:00–0:30 | **Checkpoint 0, identity** | e-learning profile page (elearn.just.edu.jo → Profile) with name and student ID, 5 s. Face on camera: name, student ID, "Lab 5", today's date. Run `echo "AI381 <StudentID> $(date)"`. Say you used the Lab 5 starter as the base service. |
| 0:30–1:45 | **Checkpoint 1**: manifests, healthy pods | `deploy/deployment.yaml`: no `replicas` (HPA owns it), requests/limits, the three probes (startup / readiness / liveness, and why each), the securityContext (non-root 10001, read-only root, drop ALL, seccomp) and the `restricted` namespace label. `hpa.yaml` (2–6 pods, 60 % CPU). `httproute.yaml` (Gateway API, successor to Ingress). Then `kubectl -n churn get pods,hpa,httproute` and `kubectl -n churn describe pod <pod> \| grep -A3 -E "Liveness\|Readiness"`; pods `1/1 Running`. |
| 1:45–3:30 | **Checkpoint 2**: CI → Argo CD; bad rollout and rollback | GitHub Actions run: test → build → `gitops` job; the bot commit `deploy: churn-api <sha>` changing `newTag`. Argo CD: synced to that commit. `curl -s localhost:8080/health` shows the new SHA. Then `bash scripts/bad-rollout.sh`: new pod `CrashLoopBackOff`, old pods still `Running`, `curl` still works, logs show the missing model file, Argo CD "Degraded". `bash scripts/rollback.sh`: `git revert`, Argo CD syncs, rollout completes, Healthy. |
| 3:30–4:45 | **Checkpoint 3**: dashboard under load, HPA scaling | `k6 run loadtest/k6-predict.js`. Grafana: RPS rising, p95 latency, error rate ~0, prediction distribution filling. Terminal 2: HPA TARGETS above 60 %, REPLICAS 2 → 4 → 6; Grafana replicas panel. Point at p95 dropping once new pods are Ready. Show the k6 summary (thresholds passed). |
| 4:45–5:45 | **Checkpoint 4**: SLO and alert | `SLO.md` (SLI, 99.5 % / 28 days, budget), `deploy/slo-rules.yaml` (burn-rate alert 14.4× over 1 h and 5 min). `bash scripts/chaos.sh on` with k6 running: error-rate panel jumps, burn rate red, Prometheus `/alerts` pending → **firing**. `bash scripts/chaos.sh off`. |
| 5:45–6:45 | **Checkpoint 5**: drift report and COST.md | `drift/report/drift_report.html`: which columns drifted (monthly_charges, tenure_months, support_calls, contract, internet_service, churn_probability) and the drift scores. Say what the shift was (6 of 6 columns drifted; mean churn probability 0.30 → 0.70). Mention the `--no-shift` control run: 1 of 6 columns (internet_service) is flagged by chance, so the dataset is *not* drifted. `COST.md`: 2 × D2s_v5 ≈ $205/month, what dominates, how to cut it. |
| 6:45–7:45 | **Checkpoint 6, reflection** | 3–4 points from `REFLECTION.md`, **in your own words**: why, plus a trade-off or failure case. |

## Useful one-liners while recording

```bash
kubectl -n churn get pods -o wide
kubectl -n churn rollout history deploy/churn-api
kubectl -n argocd get application churn-api
kubectl -n churn top pods
kubectl -n churn get events --sort-by=.lastTimestamp | tail
```
