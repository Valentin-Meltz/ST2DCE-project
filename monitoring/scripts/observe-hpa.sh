#!/usr/bin/env bash

# Record HPA activity, deployment availability and CPU consumption.
# Intended for the local Task API development cluster.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

CONTEXT="kind-st2dce-dev"
NAMESPACE="task-api"
DEPLOYMENT="task-api"

INTERVAL=10
DURATION=420

EVIDENCE_DIR="docs/evidence/hpa"
TIMESTAMP="$(date -u +%Y%m%dT%H%M%SZ)"

LOG_FILE="$EVIDENCE_DIR/observation-$TIMESTAMP.log"
CSV_FILE="$EVIDENCE_DIR/scaling-$TIMESTAMP.csv"

if [ "$(kubectl config current-context)" != "$CONTEXT" ]; then
    echo "[ERROR] Expected Kubernetes context: $CONTEXT"
    exit 1
fi

kubectl --context "$CONTEXT" \
    -n "$NAMESPACE" get hpa "$DEPLOYMENT" >/dev/null

mkdir -p "$EVIDENCE_DIR"

echo "timestamp,cpu_percent,target_percent,current_replicas,desired_replicas,available_replicas" \
    > "$CSV_FILE"

kube() {
    kubectl --context "$CONTEXT" -n "$NAMESPACE" "$@"
}

observe() {
    local now hpa deployment cpu target current desired available

    now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

    hpa="$(kube get hpa "$DEPLOYMENT" -o json)"
    deployment="$(kube get deployment "$DEPLOYMENT" -o json)"

    cpu="$(jq -r '.status.currentMetrics[]?
        | select(.resource.name == "cpu")
        | .resource.current.averageUtilization // "NA"' <<< "$hpa")"

    target="$(jq -r '.spec.metrics[]
        | select(.resource.name == "cpu")
        | .resource.target.averageUtilization' <<< "$hpa")"

    current="$(jq -r '.status.currentReplicas // 0' <<< "$hpa")"
    desired="$(jq -r '.status.desiredReplicas // 0' <<< "$hpa")"
    available="$(jq -r '.status.availableReplicas // 0' <<< "$deployment")"

    cpu="${cpu:-NA}"

    echo "=================================================="
    echo "Timestamp: $now"
    echo "CPU utilization: $cpu% / $target%"
    echo "Current replicas: $current"
    echo "Desired replicas: $desired"
    echo "Available replicas: $available"
    echo

    kube get pods -l app=task-api -o wide

    echo

    kube top pods -l app=task-api || true

    echo "$now,$cpu,$target,$current,$desired,$available" \
        >> "$CSV_FILE"

    echo
}

finish() {
    echo
    echo "=== FINAL HPA STATUS ==="
    kube describe hpa "$DEPLOYMENT" || true

    echo
    echo "=== HPA EVENTS ==="

    kube get events \
        --field-selector involvedObject.kind=HorizontalPodAutoscaler,involvedObject.name=task-api \
        --sort-by=.metadata.creationTimestamp || true

    echo
    echo "Observation completed."
    echo "Log file: $LOG_FILE"
    echo "CSV file: $CSV_FILE"
}

{
    echo "TASK API - HPA OBSERVATION"
    echo "Context: $CONTEXT"
    echo "Namespace: $NAMESPACE"
    echo "Duration: $DURATION seconds"
    echo "Interval: $INTERVAL seconds"
    echo "Started: $(date -u +%Y-%m-%dT%H:%M:%SZ)"

    echo
    echo "=== DEPLOYED IMAGE ==="

    kube get deployment "$DEPLOYMENT" \
        -o jsonpath='{.spec.template.spec.containers[0].image}'

    echo
    echo

    start="$(date +%s)"

    while [ "$(($(date +%s) - start))" -lt "$DURATION" ]; do
        observe
        sleep "$INTERVAL"
    done

    finish

} 2>&1 | tee "$LOG_FILE"