#!/usr/bin/env bash
# Installs the monitoring stack in the namespace "monitoring" of the current
# kubectl context (the kind cluster created by infra/cluster):
#   - kube-prometheus-stack: Prometheus, Alertmanager, Grafana, kube-state-metrics
#   - Loki: log storage
#   - Alloy: log collection from every pod
# then applies the ServiceMonitor, the alert rules and the dashboard.
#
# Usage (from the repository root):  ./monitoring/install.sh
# Remove everything:                  ./monitoring/install.sh --uninstall
set -euo pipefail

NAMESPACE=monitoring
DIR="$(cd "$(dirname "$0")" && pwd)"

# Pinned chart versions (reproducible install).
KPS_VERSION="${KPS_VERSION:-87.19.2}"
# 6.55.0 is the last Loki chart published in the grafana repository; newer
# versions live in grafana-community/helm-charts with different values.
LOKI_VERSION="${LOKI_VERSION:-6.55.0}"
# Set ALLOY_VERSION to pin the Alloy chart (empty = latest).
ALLOY_VERSION="${ALLOY_VERSION:-}"

if [[ "${1:-}" == "--uninstall" ]]; then
  kubectl delete -k "$DIR" --ignore-not-found
  helm uninstall alloy loki monitoring -n "$NAMESPACE" || true
  kubectl delete namespace "$NAMESPACE" --ignore-not-found
  exit 0
fi

echo "Context: $(kubectl config current-context)"

helm repo add prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null 2>&1 || true
helm repo add grafana https://grafana.github.io/helm-charts >/dev/null 2>&1 || true
helm repo update prometheus-community grafana

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

echo "==> kube-prometheus-stack $KPS_VERSION"
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  --namespace "$NAMESPACE" --version "$KPS_VERSION" \
  -f "$DIR/values/kube-prometheus-stack.yaml" \
  --wait --timeout 10m

echo "==> loki $LOKI_VERSION"
helm upgrade --install loki grafana/loki \
  --namespace "$NAMESPACE" --version "$LOKI_VERSION" \
  -f "$DIR/values/loki.yaml" \
  --wait --timeout 10m

echo "==> alloy ${ALLOY_VERSION:-latest}"
helm upgrade --install alloy grafana/alloy \
  --namespace "$NAMESPACE" ${ALLOY_VERSION:+--version "$ALLOY_VERSION"} \
  -f "$DIR/values/alloy.yaml" \
  --wait --timeout 5m

echo "==> ServiceMonitor, alert rules and dashboard"
kubectl apply -k "$DIR"

cat <<EOF

Monitoring is installed. Open Grafana:
  kubectl -n $NAMESPACE port-forward svc/monitoring-grafana 3001:80
  http://localhost:3001  (user: admin)
  password: kubectl -n $NAMESPACE get secret monitoring-grafana -o jsonpath='{.data.admin-password}' | base64 -d

Prometheus:    kubectl -n $NAMESPACE port-forward svc/monitoring-kube-prometheus-prometheus 9090
Alertmanager:  kubectl -n $NAMESPACE port-forward svc/monitoring-kube-prometheus-alertmanager 9093
EOF
