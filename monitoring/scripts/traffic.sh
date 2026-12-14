#!/usr/bin/env bash

set -euo pipefail

CONTEXT="kind-st2dce-dev"
NAMESPACE="monitoring"
POD_NAME="incident-traffic-$(date +%s)-$$"

if [ "$(kubectl config current-context)" != "$CONTEXT" ]; then
    echo "[ERROR] Expected Kubernetes context: $CONTEXT"
    exit 1
fi

cleanup() {
    kubectl --context "$CONTEXT" \
        -n "$NAMESPACE" \
        delete pod "$POD_NAME" \
        --ignore-not-found \
        --wait=false >/dev/null 2>&1 || true
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo "[INFO] Starting traffic generator: $POD_NAME"

kubectl --context "$CONTEXT" \
    -n "$NAMESPACE" \
    run "$POD_NAME" \
    --image=curlimages/curl:8.12.1 \
    --labels=app=incident-traffic \
    --restart=Never \
    --rm -i \
    --command -- sh -c '
        while true; do
            printf "%s " "$(date -u +%Y-%m-%dT%H:%M:%SZ)"

            curl -sS \
                --max-time 10 \
                -o /dev/null \
                -w "HTTP %{http_code} | Duration: %{time_total}s\n" \
                http://task-api.task-api.svc.cluster.local/tasks \
                || true

            sleep 0.2
        done
    '
