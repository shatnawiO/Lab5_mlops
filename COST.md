# COST.md: what this deployment would cost per month on AKS

The same deployment as on minikube: the churn API (2–6 pods, HPA), Envoy Gateway, Argo CD and
kube-prometheus-stack (Prometheus, Grafana, Alertmanager), moved to Azure Kubernetes Service.

> **Prices.** Approximate Azure list prices: USD, pay-as-you-go, Linux, East US region, 730 hours per month.
> Prices change and differ by region (regions near Jordan, such as UAE North, usually cost a little more).
> **Check each line in the [Azure Pricing Calculator](https://azure.microsoft.com/pricing/calculator/) before submitting,
> and write the date you checked here:** `2026-12-19`

## 1. How much cluster do we need? (sizing from our own requests)

| Workload | CPU request | Memory request | Source |
|---|---|---|---|
| churn-api at its HPA maximum: 6 pods × 100m / 256 Mi | 600m | 1.5 Gi | `deploy/deployment.yaml`, `deploy/hpa.yaml` |
| Prometheus | 100m | 400 Mi | `monitoring/values.yaml` |
| Alertmanager | 20m | 64 Mi | `monitoring/values.yaml` |
| Grafana, kube-state-metrics, node-exporter (estimate) | 200m | 400 Mi | chart defaults |
| Argo CD, 5–7 components (estimate) | 250m | 1 Gi | upstream install |
| Envoy Gateway controller + 1 Envoy proxy (estimate) | 200m | 400 Mi | chart defaults |
| AKS system pods: CoreDNS, metrics-server, CSI drivers, … (estimate) | 500m | 800 Mi | typical AKS node |
| **Total at peak** | **≈ 1.9 vCPU** | **≈ 4.6 Gi** | |

One `Standard_D2s_v5` node has 2 vCPU / 8 GiB, of which about 1.9 vCPU / 6 GiB is allocatable after AKS reserves
its share. One node would *almost* fit, with no headroom and no redundancy. **Choice: 2 × Standard_D2s_v5**
(about 3.8 vCPU / 12 GiB allocatable, roughly 50 % headroom, and a node can fail or be upgraded without an outage,
which is what `minReplicas: 2` and the PodDisruptionBudget assume).

Why not the cheaper B-series (burstable)? Their CPU is throttled after the credits run out, which is exactly
when the HPA needs it: the load test would show latency spikes caused by the VM, not by our service.

## 2. Monthly cost

| Item | Unit price (approx.) | Qty | Per month |
|---|---|---|---|
| AKS control plane, **Free tier** (no uptime SLA) | $0 | 1 | **$0.00** |
| Nodes: Standard_D2s_v5 | $0.096 / hour | 2 × 730 h | **$140.16** |
| OS disks: Premium SSD P10, 128 GiB (AKS default for this size) | $19.71 / month | 2 | **$39.42** |
| Standard Load Balancer (created by AKS; Envoy's `LoadBalancer` service uses it) | $0.025 / hour (first 5 rules) | 730 h | **$18.25** |
| Standard public IPs (outbound + the Gateway) | $0.005 / hour | 2 × 730 h | **$7.30** |
| Container registry: GHCR (public package) | $0 | | **$0.00** |
| Data out: first 100 GB/month free; our JSON responses are under 200 bytes | ~$0 | | **$0.00** |
| Monitoring: self-hosted Prometheus/Grafana inside the cluster (already counted in the nodes) | $0 | | **$0.00** |
| **Total, always on** | | | **≈ $205 / month** |

### Variants

| Scenario | What changes | Per month |
|---|---|---|
| **A. Lab-equivalent** (above) | Free tier, 2 nodes, always on | **≈ $205** |
| **B. Production-ready** | + Standard tier ($0.10/h = $73, gives the uptime SLA), + a 3rd node for zone redundancy ($70.08 + $19.71 disk), + 32 GiB Premium SSD for Prometheus so the 28-day SLO can be measured (≈ $5) | **≈ $373** |
| **C. Student / dev** | Scenario A, but `az aks stop` outside working hours: about 60 h/month running. Compute is billed only while running; disks, load balancer and IPs keep billing | ≈ $11.52 + $39.42 + $18.25 + $7.30 = **≈ $76** |
| **D. Committed** | Scenario A with 1-year reserved instances for the 2 nodes (≈ 35–40 % off compute) | **≈ $150–155** |

## 3. Cost per prediction

Assume an average of 20 requests per second, all month: 20 × 3,600 × 730 ≈ **52.6 million predictions/month**.
$205 / 52.6 M ≈ **$0.004 per 1,000 predictions**. At this scale the cost is almost all *fixed* (nodes that must
exist anyway); the HPA only adds pods inside the nodes we already pay for. To make cost follow traffic, the
**cluster autoscaler** (`--enable-cluster-autoscaler --min-count 2 --max-count 4`) would add nodes only under real load.

Replace 20 req/s with the throughput from your own k6 run (the "http_reqs" line) to get a measured number.

## 4. Where the money goes, and what I would cut first

1. **Nodes are about 70 % of the bill.** The biggest lever is turning them off (`az aks stop`) when nobody uses
   the cluster, or committing for a year (reserved instances / savings plan).
2. **The observability stack costs about as much as the app.** Prometheus, Grafana and Argo CD request more
   memory than two API pods. For one small service, Azure Container Apps (Lab 3) is cheaper: it scales to zero
   and has no idle nodes. AKS pays off when many services share the same nodes and the same platform tools.
3. **Not counted:** Container Insights / Log Analytics (billed per GB ingested, can easily exceed the nodes if all
   logs are sent), Azure Monitor managed Prometheus and Managed Grafana (alternatives to self-hosting), and
   engineering time to run upgrades. I left Container Insights off on purpose and would only turn it on with a
   daily ingestion cap.

## How to reproduce the estimate

```bash
az aks create -g rg-ai381-lab5 -n aks-ai381-lab5 --tier free \
  --node-count 2 --node-vm-size Standard_D2s_v5 --generate-ssh-keys
# Then in the Pricing Calculator: "Azure Kubernetes Service (AKS)" (2 × D2s v5, Free tier),
# "Load Balancer" (Standard, 5 rules), "IP Addresses" (2 Standard static), "Managed Disks" (2 × P10).
```
