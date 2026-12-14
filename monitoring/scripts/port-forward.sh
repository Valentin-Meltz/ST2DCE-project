#!/usr/bin/env bash

set -eo pipefail

CONTEXT="kind-st2dce-dev"
PIDS=()
LOG_DIR=$(mktemp -d)

cleanup() {
    echo
    echo "[INFO] Stopping port-forwards..."

    for pid in "${PIDS[@]}"; do
        kill "$pid" 2>/dev/null || true
    done

    for pid in "${PIDS[@]}"; do
        wait "$pid" 2>/dev/null || true
    done

    rm -rf "$LOG_DIR"
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if [ "$(kubectl config current-context)" != "$CONTEXT" ]; then
    echo "[ERROR] Expected Kubernetes context: $CONTEXT"
    exit 1
fi

for port in 8080 9090 3000 9093 3100; do
    if lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1; then
        echo "[ERROR] Local port $port is already occupied."
        exit 1
    fi
done

forward() (
    namespace="$1"
    service="$2"
    local_port="$3"
    remote_port="$4"

    child_pid=""

    stop_worker() {
        if [ -n "$child_pid" ]; then
            kill "$child_pid" 2>/dev/null || true
            wait "$child_pid" 2>/dev/null || true
        fi
        exit 0
    }

    trap stop_worker INT TERM

    while true; do
        echo "[INFO] Connecting $service on port $local_port"

        kubectl --context "$CONTEXT" \
            -n "$namespace" \
            port-forward "svc/$service" \
            "$local_port:$remote_port" &

        child_pid=$!

        wait "$child_pid" || true
        child_pid=""

        echo "[WARN] $service disconnected. Retrying in 3s..."
        sleep 3
    done
)

forward task-api task-api 8080 80 \
    > "$LOG_DIR/task-api.log" 2>&1 &
PIDS+=("$!")

forward monitoring monitoring-kube-prometheus-prometheus 9090 9090 \
    > "$LOG_DIR/prometheus.log" 2>&1 &
PIDS+=("$!")

forward monitoring monitoring-grafana 3000 80 \
    > "$LOG_DIR/grafana.log" 2>&1 &
PIDS+=("$!")

forward monitoring monitoring-kube-prometheus-alertmanager 9093 9093 \
    > "$LOG_DIR/alertmanager.log" 2>&1 &
PIDS+=("$!")

forward monitoring loki-gateway 3100 80 \
    > "$LOG_DIR/loki.log" 2>&1 &
PIDS+=("$!")

echo "=========================================="
echo "  OBSERVABILITY PORT-FORWARDS"
echo "=========================================="
echo "Task API:     http://localhost:8080"
echo "Prometheus:   http://localhost:9090"
echo "Grafana:      http://localhost:3000"
echo "Alertmanager: http://localhost:9093"
echo "Loki:         http://localhost:3100"
echo
echo "Automatic reconnection enabled."
echo "Logs: $LOG_DIR"
echo "Press Ctrl+C to stop."
echo "=========================================="

wait
