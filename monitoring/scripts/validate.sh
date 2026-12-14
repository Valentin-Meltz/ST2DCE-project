#!/usr/bin/env bash

set -uo pipefail

PASS=0
FAIL=0

GREEN='\033[0;32m'
RED='\033[0;31m'
NC='\033[0m'

check() {
    local name="$1"
    shift

    if "$@" >/dev/null 2>&1; then
        printf "${GREEN}[PASS]${NC} %s\n" "$name"
        PASS=$((PASS + 1))
    else
        printf "${RED}[FAIL]${NC} %s\n" "$name"
        FAIL=$((FAIL + 1))
    fi
}

http() {
    curl -fsS --max-time 10 "$1"
}

prom() {
    curl -fsSG --max-time 10 \
        http://localhost:9090/api/v1/query \
        --data-urlencode "query=$1"
}

loki() {
    curl -fsSG --max-time 10 \
        http://localhost:3100/loki/api/v1/query_range \
        --data-urlencode "query=$1" \
        --data-urlencode "limit=100"
}

metric_exists() {
    prom "$1" | jq -e '
        .status == "success"
        and (.data.result | length > 0)
    '
}

metric_finite() {
    prom "$1" | jq -e '
        .status == "success"
        and (.data.result | length > 0)
        and all(.data.result[];
            (.value[1] | tonumber? | isfinite) == true
        )
    '
}

GRAFANA_USER=$(kubectl -n monitoring get secret \
    monitoring-grafana \
    -o jsonpath='{.data.admin-user}' | base64 -d)

GRAFANA_PASSWORD=$(kubectl -n monitoring get secret \
    monitoring-grafana \
    -o jsonpath='{.data.admin-password}' | base64 -d)

grafana() {
    curl -fsS --max-time 10 \
        -u "$GRAFANA_USER:$GRAFANA_PASSWORD" \
        "http://localhost:3000/api/$1"
}

echo "=========================================="
echo "  TASK API - OBSERVABILITY VALIDATION"
echo "=========================================="
echo "Date: $(date)"
echo "Context: $(kubectl config current-context)"
echo

# Kubernetes

check "T01 - Kubernetes nodes ready" \
    kubectl wait --for=condition=Ready \
    nodes --all --timeout=10s

check "T02 - Two Task API replicas available" \
    bash -c '
        kubectl -n task-api get deployment task-api -o json |
        jq -e ".status.availableReplicas == 2"
    '

check "T03 - API health" \
    http http://localhost:8080/health

check "T04 - API readiness" \
    http http://localhost:8080/ready

# Prometheus

check "T05 - Prometheus ready" \
    http http://localhost:9090/-/ready

two_targets() {
    prom 'up{namespace="task-api",service="task-api"}' |
        jq -e '
            .data.result | length == 2
            and all(.[]; .value[1] == "1")
        '
}

check "T06 - Two healthy Prometheus targets" two_targets

check "T07 - HTTP metrics" metric_exists \
    'http_requests_total{namespace="task-api",service="task-api"}'

check "T08 - Latency metrics" metric_exists \
    'http_request_duration_seconds_bucket{namespace="task-api",service="task-api"}'

check "T09 - PostgreSQL metrics" metric_exists \
    'db_pool_connections{namespace="task-api",service="task-api"}'

# Grafana

check "T10 - Grafana health" \
    http http://localhost:3000/api/health

dashboard_exists() {
    grafana dashboards/uid/task-api-observability |
        jq -e '
            .dashboard.uid == "task-api-observability"
            and (.dashboard.panels | length > 0)
        '
}

check "T11 - Grafana dashboard" dashboard_exists

datasource_health() {
    grafana "datasources/uid/$1/health" |
        jq -e '.status == "OK"'
}

check "T12 - Prometheus datasource" \
    datasource_health prometheus

# SLI / SLO

HTTP='http_requests_total{namespace="task-api",service="task-api"}'
ERRORS='http_requests_total{namespace="task-api",service="task-api",status_code=~"5.."}'

SLI="100 * (1 - (sum(rate($ERRORS[5m])) or (0 * sum(rate($HTTP[5m])))) / sum(rate($HTTP[5m])))"

SLO="100 * (1 - (sum(increase($ERRORS[24h])) or (0 * sum(increase($HTTP[24h])))) / sum(increase($HTTP[24h])))"

check "T13 - SLI computable" \
    metric_finite "$SLI"

check "T14 - SLO computable" \
    metric_finite "$SLO"

# Alerts

alerts_valid() {
    http http://localhost:9090/api/v1/rules |
        jq -e '
            [
                .data.groups[]
                | select(.name == "task-api.alerts")
                | .rules[]
            ]
            | length == 3
            and all(.[];
                .health == "ok"
                and (.lastError // "") == ""
            )
        '
}

check "T15 - Three healthy alert rules" alerts_valid

check "T16 - Alertmanager ready" \
    http http://localhost:9093/-/ready

# Loki / Alloy

check "T17 - Loki API available" \
    http http://localhost:3100/loki/api/v1/labels

check "T18 - Alloy available" \
    kubectl -n monitoring rollout status \
    deployment/alloy --timeout=10s

logs_exist() {
    loki '{namespace="task-api",app="task-api"}' |
        jq -e '
            .status == "success"
            and ([.data.result[].values[]] | length > 0)
        '
}

check "T19 - Centralized logs" logs_exist

json_logs() {
    loki '{namespace="task-api",app="task-api"} | json | __error__="" | status=200' |
        jq -e '
            .status == "success"
            and ([.data.result[].values[]] | length > 0)
        '
}

check "T20 - Structured HTTP logs" json_logs

two_log_pods() {
    local pod

    for pod in $(kubectl -n task-api get pods \
        -l app=task-api \
        -o jsonpath='{.items[*].metadata.name}'); do

        loki "{namespace=\"task-api\",app=\"task-api\",pod=\"$pod\"}" |
            jq -e '
                .status == "success"
                and ([.data.result[].values[]] | length > 0)
            ' >/dev/null || return 1
    done

    local count
    count=$(kubectl -n task-api get pods \
        -l app=task-api -o json |
        jq '.items | length')

    [ "$count" -eq 2 ]
}

check "T21 - Logs from both replicas" two_log_pods

check "T22 - Loki datasource" \
    datasource_health loki

# Summary

echo
echo "=========================================="
echo "                 SUMMARY"
echo "=========================================="

printf "${GREEN}Passed: %s${NC}\n" "$PASS"
printf "${RED}Failed: %s${NC}\n" "$FAIL"

echo "Total: $((PASS + FAIL))"

if [ "$FAIL" -eq 0 ]; then
    printf "${GREEN}ALL CHECKS PASSED${NC}\n"
    exit 0
else
    printf "${RED}VALIDATION FAILED${NC}\n"
    exit 1
fi