# Task API — Observability

## 1. Overview

This observability stack provides application monitoring,
centralized logging, alerting and incident management
capabilities for Task API.

## 2. Architecture

Task API exposes Prometheus metrics through /metrics
and structured JSON logs through standard output.

- Prometheus collects application metrics.
- Grafana visualizes metrics and logs.
- Alertmanager manages active alerts.
- Alloy collects Kubernetes application logs.
- Loki stores and indexes centralized logs.

All monitoring components are deployed in the monitoring
Kubernetes namespace.

## 3. Prerequisites

- Docker
- kind
- kubectl
- Terraform
- Helm
- Python 3
- jq
- curl
- lsof

The Task API development environment must be running.

## 4. Installation

The monitoring stack requires the development environment
provisioned by Terraform.

Follow the [local deployment procedure](../README.md#deploy-locally)
to provision the cluster and deploy Task API and PostgreSQL.

### Kubernetes context

Terraform generates a dedicated kubeconfig file for each
development environment.

From the repository root, run the following commands in every
terminal used for monitoring or incident management:

```bash
export KUBECONFIG="$PWD/infra/kubeconfig-st2dce-dev"
kubectl config current-context
```

Expected output:

```text
kind-st2dce-dev
```

Verify that the cluster is reachable and the application is ready:

```bash
kubectl get nodes
kubectl -n task-api get pods
kubectl -n task-api rollout status deployment/task-api
```

All nodes must be ready and both application replicas must
be available before installing the monitoring stack.

Stop the procedure if the Kubernetes context differs from
`kind-st2dce-dev`.

Using the dedicated kubeconfig keeps the development environment
isolated from the user's default Kubernetes configuration.

### Install the monitoring stack

```bash
./monitoring/scripts/install.sh
```

The installation script performs the following operations:

1. Checks the application deployment and required dependencies.
2. Configures the Helm repositories.
3. Installs Prometheus, Grafana and Alertmanager.
4. Configures application metrics collection.
5. Applies the alert rules.
6. Installs Loki.
7. Installs Alloy.
8. Configures the Grafana Loki datasource.
9. Generates and installs the Task API dashboard.

Helm chart versions are pinned in
[versions.env](versions.env).

Expected output:

```text
INSTALLATION COMPLETED
```

Verify the monitoring workloads:

```bash
kubectl -n monitoring get pods
```

Wait for the monitoring components to become ready before
starting the port-forwards.
## 5. Accessing the stack

Run:

    ./monitoring/scripts/port-forward.sh

| Component | Address |
|---|---|
| Task API | http://localhost:8080 |
| Prometheus | http://localhost:9090 |
| Grafana | http://localhost:3000 |
| Alertmanager | http://localhost:9093 |
| Loki API | http://localhost:3100 |

Grafana credentials can be retrieved locally:

    kubectl -n monitoring get secret monitoring-grafana \
      -o jsonpath='{.data.admin-user}' | base64 -d

    kubectl -n monitoring get secret monitoring-grafana \
      -o jsonpath='{.data.admin-password}' | base64 -d

Never commit these credentials.

## 6. Grafana dashboard

Dashboard name: Task API Observability.

Dashboard UID: task-api-observability.

The dashboard provides:

- Available replicas.
- HTTP request rate.
- HTTP success and error rates.
- P95 and P99 response latency.
- HTTP status distribution.
- Requests per replica.
- PostgreSQL connection pool metrics.
- Process resource metrics.
- Service-level indicators.
- Service-level objective and error budget.

## 7. Service-level objectives

### SLI

The HTTP success ratio is calculated as the proportion
of observed requests that do not return HTTP 5xx errors.

### SLO

99.9% successful observed HTTP requests over a rolling
24-hour window.

### Error budget

The allowed error ratio is 0.1%.

An error budget consumption above 100% indicates that
the objective has been exceeded.

### Limitations

- HTTP 4xx responses are not counted as server failures.
- Requests that never reach the application are not counted.
- Infrastructure availability is monitored separately.
- Health, readiness and metrics endpoints are excluded.
- Without traffic, the request-based SLI is undefined.
- A newly installed stack does not contain 24 hours of history.
- Recovery does not immediately restore the rolling 24-hour SLO.

## 8. Alerting

| Alert | Condition | Duration | Severity |
|---|---|---|---|
| TaskAPIHighErrorRate | HTTP 5xx ratio > 5% | 1m | Critical |
| TaskAPIHighLatency | P95 latency > 500ms | 1m | Warning |
| TaskAPIReplicaUnavailable | Healthy scrape targets < 2 | 1m | Critical |

Error-rate and latency alerts use a two-minute
evaluation window.

All three alerts were tested in the development
environment.

Alertmanager provides local alert visibility.
External notification delivery is not configured.

## 9. Centralized logging

Open Grafana Explore and select the Loki datasource.

### All application logs

    {namespace="task-api",app="task-api"}

### Structured JSON logs

    {namespace="task-api",app="task-api"} | json

### Successful requests

    {namespace="task-api",app="task-api"} | json | status = 200

### Server errors

    {namespace="task-api",app="task-api"} | json | status >= 500

### Slow requests

    {namespace="task-api",app="task-api"} | json | duration_ms > 500

### Log volume per replica

    sum by(pod)(count_over_time({namespace="task-api",app="task-api"}[5m]))

## 10. Validation

Start synthetic traffic in a separate terminal:

    ./monitoring/scripts/traffic.sh

After metrics and logs have been collected, run:

    ./monitoring/scripts/validate.sh

The validation script performs 22 checks covering
Kubernetes, application health, Prometheus, Grafana,
Alertmanager, Loki, Alloy, metrics, SLI, SLO and logs.

Expected result:

    Passed: 22
    Failed: 0
    Total: 22
    ALL CHECKS PASSED

## 11. Controlled incident exercise

Development environment only.

Start synthetic traffic:

    ./monitoring/scripts/traffic.sh

Inject errors and latency:

    ./monitoring/scripts/inject-fault.sh

Restore normal configuration:

    ./monitoring/scripts/recover.sh

Wait for metrics and alerts to stabilize, then run:

    ./monitoring/scripts/validate.sh

Verify that all alerts are inactive and that both
application replicas are available.

See the incident runbook for the complete procedure.

## 12. Incident documentation

- [Runbook](../docs/runbook.md)
- [Incident timeline](../docs/incident-timeline.md)
- [Blameless postmortem](../docs/postmortem.md)
- [Incident evidence](../docs/evidence/incident-001/)
- [Availability alert test](../docs/evidence/availability-test/)
- [Automation tests](../docs/evidence/automation-test/)

## 13. Development limitations

This stack is designed for a local development environment.

- Prometheus retention is limited to 24 hours.
- Loki retention is configured for 24 hours.
- Persistent storage is disabled.
- Monitoring data may be lost when pods are recreated.
- Monitoring endpoints are accessed through local port-forwards.
- External alert notification delivery is not configured.
- The monitoring scripts target kind-st2dce-dev.
- The availability threshold assumes two Task API replicas.

Production deployment would require additional security,
persistent storage, capacity planning, notification
routing and high-availability configuration.
