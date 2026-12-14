#!/usr/bin/env bash

set -euo pipefail

CONTEXT=$(kubectl config current-context)

if [ "$CONTEXT" != "kind-st2dce-dev" ]; then
    echo "[ERROR] Fault injection is restricted to kind-st2dce-dev"
    exit 1
fi

echo "=========================================="
echo "  CONTROLLED INCIDENT INJECTION"
echo "=========================================="
echo "Context: $CONTEXT"
echo "Error rate: 30%"
echo "Injected latency: 1200 ms"
echo "Date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"

kubectl --context "$CONTEXT" -n task-api \
    set env deployment/task-api \
    FAULT_ERROR_RATE=0.30 \
    FAULT_LATENCY_MS=1200

kubectl --context "$CONTEXT" -n task-api \
    rollout status deployment/task-api --timeout=180s

echo "[OK] Fault configuration deployed"
