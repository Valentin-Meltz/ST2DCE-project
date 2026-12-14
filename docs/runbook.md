# Task API — Incident Response Runbook

## 1. Purpose

This runbook provides operational procedures for detecting,
investigating, mitigating and resolving incidents affecting Task API.

## 2. Service overview

| Component | Technology |
|---|---|
| Application | Node.js / Express |
| Database | PostgreSQL |
| Orchestration | Kubernetes |
| Metrics | Prometheus |
| Visualization | Grafana |
| Alerting | Alertmanager |
| Log aggregation | Loki |
| Log collection | Grafana Alloy |

Application namespace: task-api
Monitoring namespace: monitoring

## 3. Monitoring endpoints

| Service | Local endpoint |
|---|---|
| Task API | http://localhost:8080 |
| Prometheus | http://localhost:9090 |
| Grafana | http://localhost:3000 |
| Alertmanager | http://localhost:9093 |
| Loki | http://localhost:3100 |

Start local access using:

    ./monitoring/scripts/port-forward.sh

## 4. Service Level Objective

Target: 99.9% successful HTTP requests over a rolling 24-hour window.

The request success indicator is calculated as:

    SLI = 1 - (HTTP 5xx requests / total HTTP requests)

The error budget is 0.1% of observed requests.

This request-based indicator does not measure requests that never
reach the application. Replica availability is monitored separately.

When there is no traffic, the request-based SLI is undefined.

## 5. Incident response lifecycle

1. Detect the incident.
2. Acknowledge and assess its severity.
3. Investigate metrics and logs.
4. Mitigate the immediate impact.
5. Identify and correct the root cause.
6. Verify service recovery.
7. Declare all-clear.
8. Document the incident and corrective actions.

Record all important events with timestamps.

## 6. High HTTP error rate

### Alert

TaskAPIHighErrorRate

Severity: critical

Condition: HTTP 5xx error rate above 5% for at least one minute,
based on a two-minute observation window.

### Investigation

Inspect the Grafana Task API dashboard.

PromQL:

    sum(rate(http_requests_total{namespace="task-api",service="task-api",status_code=~"5.."}[2m]))
    /
    sum(rate(http_requests_total{namespace="task-api",service="task-api"}[2m]))

LogQL:

    {namespace="task-api",app="task-api"} | json | status >= 500

Inspect application configuration and deployment:

    kubectl -n task-api get pods
    kubectl -n task-api describe deployment task-api
    kubectl -n task-api rollout history deployment/task-api

Check database readiness:

    curl -fsS http://localhost:8080/ready

### Mitigation

Identify the cause before changing the deployment.

If the incident is caused by an injected fault in the development
environment, disable the fault injection:

    kubectl -n task-api set env deployment/task-api FAULT_ERROR_RATE=0

Wait for the deployment to become available:

    kubectl -n task-api rollout status deployment/task-api

For a confirmed faulty release, consider rolling back to a known
healthy revision after checking its configuration and compatibility.

### Recovery verification

- HTTP requests return successful responses.
- HTTP 5xx error rate returns below the alert threshold.
- No new unexpected HTTP 5xx logs are observed.
- The alert returns to inactive.
- Both application replicas are available.

## 7. High response latency

### Alert

TaskAPIHighLatency

Severity: warning

Condition: HTTP request P95 latency above 500 milliseconds for
at least one minute, based on a two-minute observation window.

### Investigation

PromQL:

    histogram_quantile(
      0.95,
      sum by (le) (
        rate(http_request_duration_seconds_bucket{namespace="task-api",service="task-api"}[2m])
      )
    )

LogQL:

    {namespace="task-api",app="task-api"} | json | duration_ms > 500

Inspect application and database resources:

    kubectl -n task-api get pods
    kubectl -n task-api describe deployment task-api
    kubectl -n task-api describe pod postgres-0

Check database connection pool metrics in Grafana.

### Mitigation

If caused by injected latency in the development environment:

    kubectl -n task-api set env deployment/task-api FAULT_LATENCY_MS=0

Wait for recovery:

    kubectl -n task-api rollout status deployment/task-api

For other causes, investigate database saturation, resource
constraints and recent application changes.

### Recovery verification

- P95 latency returns below 500 milliseconds.
- No new unexpected slow requests appear in Loki.
- The alert returns to inactive.
- HTTP requests remain successful.

## 8. Replica unavailable

### Alert

TaskAPIReplicaUnavailable

Severity: critical

Condition: fewer than two healthy Prometheus scrape targets
for at least one minute.

### Investigation

PromQL:

    sum(up{namespace="task-api",service="task-api"}) or vector(0)

Inspect Kubernetes resources:

    kubectl -n task-api get pods -o wide
    kubectl -n task-api get deployment task-api
    kubectl -n task-api get events --sort-by=.lastTimestamp
    kubectl -n task-api describe deployment task-api

Inspect logs:

    {namespace="task-api",app="task-api"}

Determine whether the problem is an application failure,
a scheduling issue or a monitoring connectivity issue.

### Mitigation

If the deployment was unintentionally scaled down, restore
the expected replica count:

    kubectl -n task-api scale deployment/task-api --replicas=2

Wait for recovery:

    kubectl -n task-api rollout status deployment/task-api

For other failures, correct the identified root cause.

### Recovery verification

- Two application replicas are ready.
- Two Prometheus scrape targets are healthy.
- Health and readiness endpoints return HTTP 200.
- The alert returns to inactive.

## 9. All-clear criteria

An incident may be closed when:

- The root cause has been addressed.
- Both application replicas are available.
- Health and readiness checks succeed.
- Error rate and latency remain below alert thresholds.
- Incident-related alerts are inactive.
- No new incident-related errors are observed.
- Automated observability validation succeeds.

Run:

    ./monitoring/scripts/validate.sh

## 10. Post-incident activities

Complete:

- docs/incident-timeline.md
- docs/postmortem.md

The postmortem must be blameless and include:

- Incident summary.
- User impact.
- Detection and response timeline.
- Root cause analysis.
- Five Whys analysis.
- Lessons learned.
- Corrective actions with owners and deadlines.

## 11. Safety rules

Fault injection is authorized only in the local development
environment.

Never inject faults into production.

Do not delete databases or persistent volumes during mitigation.

Do not expose credentials in incident evidence.

Restore the declarative Kubernetes configuration after an exercise.
