#!/usr/bin/env bash

set -euo pipefail

CONTEXT=$(kubectl config current-context)

if [ "$CONTEXT" != "kind-st2dce-dev" ]; then
    echo "[ERROR] Recovery script is restricted to kind-st2dce-dev"
    exit 1
fi

echo "=========================================="
echo "  TASK API RECOVERY"
echo "=========================================="
echo "Date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"

kubectl --context "$CONTEXT" -n task-api \
    set env deployment/task-api \
    FAULT_ERROR_RATE=0 \
    FAULT_LATENCY_MS=0

kubectl --context "$CONTEXT" -n task-api \
    scale deployment/task-api --replicas=2

kubectl --context "$CONTEXT" -n task-api \
    rollout status deployment/task-api --timeout=180s

echo "[OK] Normal configuration restored"
echo "Wait for metrics and alerts to stabilize."
