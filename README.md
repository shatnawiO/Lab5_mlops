# AI381 Lab 5: Ship It to Kubernetes, and See It

The churn prediction API (built on the AI381 Lab 5 starter, a working Lab 3 solution), delivered to minikube by
GitOps and made observable: GitHub Actions builds the image and writes its tag into `deploy/`; Argo CD syncs `deploy/`
to the cluster; Prometheus and Grafana watch it, with one SLO and burn-rate alerts; an Evidently report checks drift;
`COST.md` prices the same setup on AKS.

```
 git push ──► GitHub Actions (ci.yml)                       Argo CD (in the cluster)
              test → build → scan → push ghcr.io/…:<sha>    polls deploy/ on main
              └─► gitops job: commit newTag=<sha> ──────────► kustomize build deploy/ → apply
                                                                     │
   k6 ──► Envoy Gateway ──HTTPRoute──► Service ──► churn-api pods (2–6, HPA on CPU)
                                                     │ /metrics
                              Prometheus ◄── ServiceMonitor        Grafana dashboard (ConfigMap)
                              PrometheusRule: SLO + alerts ──► Alertmanager
```

## Where each deliverable is

| Deliverable | File(s) |
|---|---|
| `deploy/` folder (Argo CD syncs it) | [`deploy/`](deploy/): Namespace (restricted Pod Security), Deployment (probes, requests/limits, non-root, read-only root filesystem), Service, HPA, PodDisruptionBudget, Gateway, **HTTPRoute**, ServiceMonitor, PrometheusRule, dashboard ConfigMap |
| Argo CD application | [`argocd/application.yaml`](argocd/application.yaml) |
| CI updates the image tag by commit | [`.github/workflows/ci.yml`](.github/workflows/ci.yml), job `gitops` |
| Bad rollout and rollback | [`scripts/bad-rollout.sh`](scripts/bad-rollout.sh), [`scripts/rollback.sh`](scripts/rollback.sh) |
| Dashboard JSON | [`deploy/dashboards/churn-api.json`](deploy/dashboards/churn-api.json): RPS, p95 latency, error rate, prediction distribution (+ HPA replicas, SLO) |
| SLO definition | [`SLO.md`](SLO.md) and [`deploy/slo-rules.yaml`](deploy/slo-rules.yaml) |
| Load test | [`loadtest/k6-predict.js`](loadtest/k6-predict.js) |
| Drift report | [`drift/drift_report.py`](drift/drift_report.py), output in `drift/report/drift_report.html` |
| COST.md | [`COST.md`](COST.md) |
| Video plan | [`VIDEO_GUIDE.md`](VIDEO_GUIDE.md), [`REFLECTION.md`](REFLECTION.md) |

## What changed in the starter's code

- `src/app/main.py`: a request that crashes is now counted as a 500 in `http_requests_total` (before, an exception
  skipped the counter, so the error-rate panel and the SLO would have missed real failures). Unknown URLs are counted
  under `path="other"`, so a scanner cannot create unlimited metric series. `CHAOS_ERROR_RATE` (default 0) injects
  500s for the SLO alert demo.
- `tests/test_api.py`: two tests for the above.
- `.github/workflows/ci.yml`: the `gitops` job.

## Run it (WSL2 Ubuntu, from the repo root)

**0. Tools:** Docker (Docker Desktop with WSL integration, or Docker Engine), then:

```bash
# kubectl, minikube, helm
curl -LO "https://dl.k8s.io/release/$(curl -Ls https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl" && sudo install kubectl /usr/local/bin/
curl -LO https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64 && sudo install minikube-linux-amd64 /usr/local/bin/minikube
curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
# k6 (official apt repository)
sudo gpg -k && sudo gpg --no-default-keyring --keyring /usr/share/keyrings/k6-archive-keyring.gpg \
  --keyserver hkp://keyserver.ubuntu.com:80 --recv-keys C5AD17C747E3415A3642D57D77C6C491D6AC1D69
echo "deb [signed-by=/usr/share/keyrings/k6-archive-keyring.gpg] https://dl.k6.io/deb stable main" | sudo tee /etc/apt/sources.list.d/k6.list
sudo apt-get update && sudo apt-get install -y k6
# Python for tests and the drift report
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements-dev.txt -r requirements-mlops.txt
```

**1. Test locally, then put the repo on GitHub**

```bash
python -m src.train.train && pytest -q tests && ruff check .
bash scripts/configure-repo.sh <github-user>/<repo>      # writes your repo into argocd/ and deploy/
git init -b main && git add . && git commit -m "Lab 5: GitOps + observability"
git remote add origin https://github.com/<github-user>/<repo>.git && git push -u origin main
```

On GitHub: **Settings → Actions → General → Workflow permissions → Read and write** (the `gitops` job pushes a
commit). Wait for the `ci` run to finish: it publishes `ghcr.io/<user>/<repo>:<sha>` and commits the new tag to
`deploy/kustomization.yaml`. Then make the package public: **Packages → the package → Package settings → Change
visibility → Public** (or minikube cannot pull it). Run `git pull` to get the bot's commit.

**2. The cluster** (minikube + metrics-server, Envoy Gateway, kube-prometheus-stack, Argo CD, the Application)

```bash
bash scripts/setup-cluster.sh
bash scripts/port-forwards.sh          # leave running in its own terminal
```

| UI | URL | Login |
|---|---|---|
| API (Gateway → HTTPRoute) | http://localhost:8080/health | |
| Argo CD | https://localhost:8443 | `admin` / printed by setup-cluster.sh |
| Grafana | http://localhost:3000 → Dashboards → "Churn API (AI381 Lab 5)" | `admin` / `change-me-in-class` |
| Prometheus alerts | http://localhost:9090/alerts | |
| Alertmanager | http://localhost:9093 | |

```bash
kubectl -n churn get pods,svc,hpa,gateway,httproute
curl -s localhost:8080/health
curl -s -X POST localhost:8080/predict -H 'Content-Type: application/json' -d @sample_request.json
```

**3. GitOps: a commit through CI into an Argo CD sync.** Change something small in `src/` (for example the API
title in `src/app/main.py`), commit, push. Watch: GitHub Actions `ci` → `gitops` commits `deploy: churn-api <sha>` →
`bash scripts/argocd-refresh.sh` → Argo CD syncs → `kubectl -n churn rollout status deploy/churn-api` →
`curl -s localhost:8080/health` shows the new `model_version` (the commit SHA).

**4. Bad rollout and rollback:** `bash scripts/bad-rollout.sh`, watch it fail safely, then `bash scripts/rollback.sh`.

**5–6. Load test, dashboard, HPA:** in two terminals `kubectl -n churn get hpa churn-api -w` and
`k6 run loadtest/k6-predict.js`, with the Grafana dashboard open.

**6. SLO alert:** `bash scripts/chaos.sh on`, keep k6 running, watch `/alerts`; then `bash scripts/chaos.sh off`.

**7. Drift report:**

```bash
python -m drift.drift_report --api http://127.0.0.1:8080   # requests go through the live service (127.0.0.1, not localhost: see below)
python -m drift.drift_report --no-shift                    # optional control run (overwrites the report)
xdg-open drift/report/drift_report.html 2>/dev/null || explorer.exe "$(wslpath -w drift/report/drift_report.html)"
```

Run the shifted version last, then commit `drift/report/`. Use `127.0.0.1`: on Windows, `localhost` tries IPv6 first and costs about 2 s per request when the server only listens on IPv4 (measured: 1,000 requests take 50 s instead of 30+ minutes). That folder is the drift-report deliverable.

**8. Cost:** see [`COST.md`](COST.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| Pods `ImagePullBackOff` | the GHCR package is still private, or `newTag` is still `replace-by-ci` (CI has not run yet) |
| Argo CD `ComparisonError` about ServiceMonitor/PrometheusRule | kube-prometheus-stack was not installed first: run setup-cluster.sh again |
| Pod rejected: `violates PodSecurity "restricted"` | a manifest lost a securityContext field; read the message, it names the field |
| HPA shows `<unknown>/60%` | `minikube addons enable metrics-server`, wait a minute |
| Gateway has no address / port-forward finds no service | `kubectl -n envoy-gateway-system get pods,svc`; the Envoy service is created when the Gateway is accepted |
| `gitops` job: `Permission denied` on push | workflow permissions are read-only, or branch protection blocks the bot |
| Grafana dashboard missing | `kubectl -n churn get cm churn-api-dashboard --show-labels` must show `grafana_dashboard=1` |
