#!/usr/bin/env bash
# Build the whole Lab 5 platform on minikube, in order. Run from the repo root in WSL2 Ubuntu:
#   bash scripts/setup-cluster.sh
# Needs: Docker, minikube, kubectl, helm. Safe to re-run (every step is idempotent).
set -euo pipefail
cd "$(dirname "$0")/.."

# Versions: check for newer releases before the lab, then pin what you used.
ENVOY_GATEWAY_VERSION="${ENVOY_GATEWAY_VERSION:-v1.6.0}"   # https://gateway.envoyproxy.io/news/releases/
ARGOCD_VERSION="${ARGOCD_VERSION:-stable}"                 # or a tag such as v3.2.0

step() { printf '\n\033[1;34m== %s\033[0m\n' "$*"; }

step "1. minikube with metrics-server (needed by the HPA)"
if ! minikube status >/dev/null 2>&1; then
  minikube start --driver=docker --cpus=4 --memory=6g --addons=metrics-server
else
  minikube addons enable metrics-server
fi
kubectl get nodes

step "2. Envoy Gateway (Gateway API CRDs + controller) and the GatewayClass 'eg'"
helm upgrade --install eg oci://docker.io/envoyproxy/gateway-helm --version "$ENVOY_GATEWAY_VERSION" \
  -n envoy-gateway-system --create-namespace
kubectl wait --timeout=5m -n envoy-gateway-system deployment/envoy-gateway --for=condition=Available
kubectl apply -f platform/gatewayclass.yaml

step "3. Prometheus + Grafana + Alertmanager (kube-prometheus-stack)"
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null 2>&1 || true
helm repo update prometheus-community
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  -n monitoring --create-namespace -f monitoring/values.yaml
kubectl -n monitoring rollout status deploy/monitoring-grafana --timeout=5m

step "4. Argo CD"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side --force-conflicts \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"
kubectl -n argocd rollout status deploy/argocd-server --timeout=5m

step "5. Point Argo CD at deploy/ in your repo"
if grep -q "your-github-user" argocd/application.yaml; then
  echo "argocd/application.yaml still has the placeholder repo. Run: bash scripts/configure-repo.sh <user>/<repo>"
  exit 1
fi
kubectl apply -n argocd -f argocd/application.yaml

step "Done"
echo "Argo CD admin password: $(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
echo "Grafana: admin / $(grep adminPassword monitoring/values.yaml | awk '{print $2}')"
echo "Next: bash scripts/port-forwards.sh   (API :8080, Grafana :3000, Prometheus :9090, Alertmanager :9093, Argo CD :8443)"
