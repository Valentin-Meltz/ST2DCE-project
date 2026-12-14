#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

CONTEXT="kind-st2dce-dev"
NAMESPACE="monitoring"

echo "=========================================="
echo "  TASK API OBSERVABILITY INSTALLATION"
echo "=========================================="

for command in kubectl helm python3 jq; do
    if ! command -v "$command" >/dev/null 2>&1; then
        echo "[ERROR] Missing dependency: $command"
        exit 1
    fi
done

if [ "$(kubectl config current-context)" != "$CONTEXT" ]; then
    echo "[ERROR] Expected Kubernetes context: $CONTEXT"
    exit 1
fi

source monitoring/versions.env

echo "[1/9] Checking Task API deployment..."

kubectl --context "$CONTEXT" \
    -n task-api \
    rollout status deployment/task-api \
    --timeout=180s

echo "[2/9] Configuring Helm repositories..."

helm repo add prometheus-community \
    https://prometheus-community.github.io/helm-charts \
    --force-update

helm repo add grafana \
    https://grafana.github.io/helm-charts \
    --force-update

helm repo update

echo "[3/9] Installing Prometheus, Grafana and Alertmanager..."

helm upgrade --install monitoring \
    prometheus-community/kube-prometheus-stack \
    --kube-context "$CONTEXT" \
    --version "$PROMETHEUS_VERSION" \
    --namespace "$NAMESPACE" \
    --create-namespace \
    --values monitoring/prometheus/values.yaml \
    --wait \
    --timeout 15m

echo "[4/9] Configuring metrics collection..."

kubectl --context "$CONTEXT" apply \
    -f monitoring/prometheus/servicemonitor.yaml

echo "[5/9] Installing alert rules..."

kubectl --context "$CONTEXT" apply \
    -f monitoring/prometheus/rules.yaml

echo "[6/9] Installing Loki..."

helm upgrade --install loki grafana/loki \
    --kube-context "$CONTEXT" \
    --version "$LOKI_VERSION" \
    --namespace "$NAMESPACE" \
    --values monitoring/loki/values.yaml \
    --wait \
    --timeout 10m

echo "[7/9] Installing Alloy..."

helm upgrade --install alloy grafana/alloy \
    --kube-context "$CONTEXT" \
    --version "$ALLOY_VERSION" \
    --namespace "$NAMESPACE" \
    --values monitoring/alloy/values.yaml \
    --wait \
    --timeout 10m

echo "[8/9] Configuring Grafana datasource..."

kubectl --context "$CONTEXT" apply \
    -f monitoring/grafana/datasources/loki.yaml

echo "[9/9] Installing Grafana dashboard..."

python3 monitoring/scripts/generate-dashboard.py

jq empty monitoring/grafana/dashboards/task-api.json

kubectl --context "$CONTEXT" \
    -n "$NAMESPACE" \
    create configmap task-api-dashboard \
    --from-file=task-api.json=monitoring/grafana/dashboards/task-api.json \
    --dry-run=client -o yaml \
    | kubectl label --local -f - grafana_dashboard=1 -o yaml \
    | kubectl --context "$CONTEXT" apply -f -

echo
echo "=========================================="
echo "  INSTALLATION COMPLETED"
echo "=========================================="

kubectl --context "$CONTEXT" \
    -n "$NAMESPACE" get pods

echo
echo "Next steps:"
echo "  ./monitoring/scripts/port-forward.sh"
echo "  ./monitoring/scripts/traffic.sh"
echo "  ./monitoring/scripts/validate.sh"
