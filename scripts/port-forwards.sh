#!/usr/bin/env bash
# Open every UI on localhost. Leave this running in its own terminal; Ctrl+C stops all of them.
#   bash scripts/port-forwards.sh
set -uo pipefail

GW_SVC=$(kubectl -n envoy-gateway-system get svc \
  -l gateway.envoyproxy.io/owning-gateway-namespace=churn,gateway.envoyproxy.io/owning-gateway-name=churn-gateway \
  -o jsonpath='{.items[0].metadata.name}')

pids=()
forward() { kubectl -n "$1" port-forward "svc/$2" "$3" >/dev/null 2>&1 & pids+=($!); echo "  $4"; }

echo "Port-forwards:"
forward envoy-gateway-system "$GW_SVC" 8080:80 "API through the Gateway + HTTPRoute  http://localhost:8080/health"
forward monitoring monitoring-grafana 3000:80 "Grafana                              http://localhost:3000"
forward monitoring monitoring-kube-prometheus-prometheus 9090:9090 "Prometheus                           http://localhost:9090/alerts"
forward monitoring monitoring-kube-prometheus-alertmanager 9093:9093 "Alertmanager                         http://localhost:9093"
forward argocd argocd-server 8443:443 "Argo CD                              https://localhost:8443"

trap 'kill "${pids[@]}" 2>/dev/null' EXIT INT TERM
wait
