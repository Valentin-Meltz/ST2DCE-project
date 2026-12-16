# Horizontal Pod Autoscaler and load testing

## 1. Overview

This optional feature demonstrates horizontal autoscaling of Task API
under sustained HTTP traffic.

The Kubernetes Horizontal Pod Autoscaler (HPA) adjusts the number
of application replicas according to CPU utilization.

The experiment covers the complete scaling lifecycle:

- Initial deployment with two application replicas.
- Increased CPU consumption under synthetic traffic.
- Automatic scale-up.
- Traffic termination.
- Automatic scale-down after stabilization.
- Recovery to the initial deployment size.

The autoscaling configuration is isolated from the standard
application deployment and can be enabled independently.

## 2. Architecture

```mermaid
flowchart TD
    JOB[Load testing Job] -->|HTTP GET /tasks| SVC[Task API Service]
    SVC --> API[Task API Deployment]
    API --> DB[PostgreSQL]

    KUBELET[Kubelet] -->|Resource metrics| MS[Metrics Server]
    MS -->|CPU utilization| HPA[Horizontal Pod Autoscaler]
    HPA -->|Adjust replica count| API

    PROM[Prometheus] -->|Scrape application metrics| API
    GRAF[Grafana] -->|Query metrics| PROM
```

Metrics Server provides resource utilization metrics through
the Kubernetes Metrics API.

The HPA controller uses these metrics to calculate the desired
number of replicas. Prometheus and Grafana provide independent
visibility into application traffic, availability and performance.

## 3. Repository structure

| File | Purpose |
|---|---|
| [metrics-server/kustomization.yaml](metrics-server/kustomization.yaml) | Metrics Server installation for kind |
| [hpa/hpa.yaml](hpa/hpa.yaml) | Autoscaling policy |
| [hpa/kustomization.yaml](hpa/kustomization.yaml) | Optional HPA deployment |
| [hpa/load-test.yaml](hpa/load-test.yaml) | Bounded HTTP load generator |
| [observe-hpa.sh](../../monitoring/scripts/observe-hpa.sh) | Automated metrics and event collection |
| [plot-hpa.py](../../monitoring/scripts/plot-hpa.py) | Chart generation |
| [Evidence](../../docs/evidence/hpa/) | Recorded experiment results |

## 4. Prerequisites

Complete the standard deployment and monitoring installation
described in the [root README](../../README.md) and the
[monitoring guide](../../monitoring/README.md).

The experiment requires:

- A running `st2dce-dev` kind cluster.
- Two available Task API replicas.
- A running PostgreSQL instance.
- The `monitoring` namespace.
- kubectl with Kustomize support.
- Bash and jq.
- Python 3 and Matplotlib for optional chart generation.

All commands are executed from the repository root.

In each terminal, select the dedicated Terraform kubeconfig:

```bash
export KUBECONFIG="$PWD/infra/kubeconfig-st2dce-dev"
kubectl config current-context
```

Expected context:

```text
kind-st2dce-dev
```

Stop if the selected context differs from the expected development
environment.

Verify the initial deployment:

```bash
kubectl -n task-api get deployment task-api
kubectl -n task-api get pods
```

The deployment must report two available replicas.

## 5. Metrics Server installation

Metrics Server provides CPU and memory measurements to the
Kubernetes autoscaling controller.

The installation uses Metrics Server v0.9.1.

```bash
kubectl --context kind-st2dce-dev apply \
  -k k8s/bonus/metrics-server

kubectl --context kind-st2dce-dev -n kube-system \
  rollout status deployment/metrics-server --timeout=180s
```

Wait for the Metrics API to become available:

```bash
kubectl wait --for=condition=Available \
  apiservice/v1beta1.metrics.k8s.io --timeout=180s
```

Allow several collection cycles before checking resource usage.

```bash
kubectl top nodes
kubectl top pods -n task-api
```

Both application pods must report numerical CPU and memory values.

The local kind configuration uses `--kubelet-insecure-tls` to
support development kubelet certificates. This option is restricted
to this local experiment. Production deployments should use
trusted kubelet certificates.

## 6. Autoscaling configuration

The HPA uses the `autoscaling/v2` API and targets the existing
`task-api` Deployment.

| Parameter | Value |
|---|---|
| Minimum replicas | 2 |
| Maximum replicas | 4 |
| CPU request per replica | 50m |
| CPU limit per replica | 500m |
| Target CPU utilization | 60% |
| Target average CPU consumption | 30m |
| Scale-up stabilization | 0 seconds |
| Scale-up policy | Up to 2 additional pods per 30 seconds |
| Scale-down stabilization | 60 seconds |
| Scale-down policy | At most 1 removed pod per 30 seconds |

CPU utilization is calculated relative to the CPU request.

For example, an average consumption of 30m corresponds to 60%
utilization when each container requests 50m.

The minimum replica count preserves the availability baseline
defined by the standard Kubernetes deployment.

The maximum replica count limits resource consumption on the
local development machine.

The scale-down stabilization window reduces unnecessary scaling
when CPU utilization fluctuates.

### Enable autoscaling

```bash
kubectl --context kind-st2dce-dev apply \
  -k k8s/bonus/hpa

kubectl -n task-api get hpa
kubectl -n task-api describe hpa task-api
```

Before starting the experiment, verify that:

- Two application replicas are available.
- CPU utilization is reported.
- `AbleToScale` is True.
- `ScalingActive` is True.

### Replica ownership

The standard deployment declares `replicas: 2`.

While autoscaling is enabled, the HPA controls the desired replica
count through the Deployment scale subresource.

The dedicated HPA Kustomization only applies the autoscaler.

Avoid reapplying the standard Deployment with
`kubectl apply -k k8s/` or `./infra/env.sh up dev` during
the experiment, as these operations can reset the replica count
and interrupt the observation.

Disable the HPA before performing a standard application redeployment.

## 7. Load testing methodology

The load generator runs as a Kubernetes Job inside the
`monitoring` namespace.

| Parameter | Value |
|---|---|
| Container image | curlimages/curl:8.12.1 |
| Concurrent workers | 8 |
| Duration | 120 seconds |
| HTTP method | GET |
| Endpoint | `/tasks` |
| Delay between requests per worker | 20 ms |
| Request timeout | 5 seconds |
| Job deadline | 180 seconds |
| Automatic Job cleanup | 1800 seconds after completion |

The generator targets the internal Kubernetes Service:

```text
http://task-api.task-api.svc.cluster.local/tasks
```

Each worker creates independent HTTP connections through the
Service, allowing traffic to reach newly available replicas.

The generated traffic remains inside the local Kubernetes cluster.
The test performs read-only application requests.

### Terminal 1 — Start observation

```bash
./monitoring/scripts/observe-hpa.sh
```

The script records application resource usage and scaling decisions
approximately every 10 seconds for seven minutes.

It produces timestamped observation logs and CSV files under:

```text
docs/evidence/hpa/
```

Allow approximately 20 seconds of baseline observation before
starting the load generator.

### Terminal 2 — Start the load test

Check whether a previous load-testing Job still exists:

```bash
kubectl -n monitoring get job task-api-load-test \
  --ignore-not-found
```

If a previous Job has completed, collect its logs before removing
it using the cleanup procedure below.

Start the experiment:

```bash
kubectl --context kind-st2dce-dev create \
  -f k8s/bonus/hpa/load-test.yaml
```

Wait until the load generator is ready:

```bash
kubectl -n monitoring wait \
  --for=condition=Ready \
  pod -l job-name=task-api-load-test \
  --timeout=120s
```

Capture the load generator output:

```bash
kubectl -n monitoring logs -f job/task-api-load-test \
  | tee "docs/evidence/hpa/load-test-$(date -u +%Y%m%dT%H%M%SZ).log"
```

The Job automatically stops generating traffic after 120 seconds.

Verify successful completion:

```bash
kubectl -n monitoring wait \
  --for=condition=complete \
  job/task-api-load-test \
  --timeout=180s
```

Keep the observation script running until scale-down is complete.

### Optional live observation

In an additional terminal configured with the same kubeconfig:

```bash
kubectl -n task-api get hpa --watch
```

Press Ctrl+C to stop watching.

Additional diagnostic commands:

```bash
kubectl -n task-api top pods
kubectl -n task-api get deployment task-api
kubectl -n task-api describe hpa task-api
kubectl -n task-api get pods -o wide
```

## 8. Experimental results

The experiment was performed on 16 December 2026 using a
single-node kind cluster.

| Environment | Version |
|---|---|
| Kubernetes | v1.37.0 |
| kubectl | v1.37.0 |
| kind | v0.33.0 |
| Metrics Server | v0.9.1 |
| Application image tag | `81fd489bff9cf38cc834c55aea0f913c562305d2` |

### Scaling behavior

![Task API horizontal autoscaling results](../../docs/evidence/hpa/hpa-scaling.png)

| Measurement | Observed result |
|---|---:|
| Load duration | 120 seconds |
| Concurrent workers | 8 |
| Successful HTTP requests | 35,851 |
| Failed HTTP requests | 0 |
| Average throughput | 298.76 requests/s |
| Initial CPU utilization | 10% |
| Peak CPU utilization | 136% |
| Target CPU utilization | 60% |
| Initial replicas | 2 |
| Maximum available replicas | 4 |
| Final available replicas | 2 |
| Time to four available replicas | 45 seconds |
| Time from traffic termination to two available replicas | 119 seconds |
| Successful rescaling events | 4 |

### Experiment timeline

All timestamps are expressed in UTC.

| Time | CPU | Available replicas | Event |
|---|---:|---:|---|
| 00:44:07 | 10% | 2 | Initial observation |
| 00:45:24 | — | — | Load generation started |
| 00:45:49 | 89% | 2 | Third replica requested |
| 00:45:59 | 89% | 3 | Third replica available |
| 00:46:09 | 136% | 4 | Maximum capacity reached |
| 00:47:24 | — | — | Load generation stopped |
| 00:47:51 | 46% | 4 | CPU below target |
| 00:48:52 | 8% | 3 | First scale-down |
| 00:49:23 | 10% | 2 | Initial capacity restored |
| 00:49:33 | 12% | 2 | Stable deployment |

The HPA increased the deployment capacity by 100% during the
experiment.

Peak CPU utilization reached 136% of the requested CPU resources.
This corresponds to approximately 68m per replica and remains
below the configured 500m CPU limit.

After traffic stopped, the controller retained additional
capacity during the stabilization period and progressively
returned to two replicas.

No manual scaling operation was performed during the experiment.

## 9. Observability validation

Prometheus independently confirmed that the number of healthy
application targets increased from two to four and returned to two.

### Healthy application targets

```promql
sum(up{namespace="task-api",service="task-api"})
```

| Measurement | Result |
|---|---:|
| Minimum healthy targets | 2 |
| Maximum healthy targets | 4 |
| Final healthy targets | 2 |

### Traffic distribution

```promql
sum by (pod) (
  increase(
    http_requests_total{
      namespace="task-api",
      service="task-api"
    }[4m]
  )
)
```

The following estimates were obtained from the four-minute
window ending at 00:48:00 UTC.

| Pod | Estimated requests |
|---|---:|
| task-api-5b7d5c4644-khrpc | 12,149 |
| task-api-5b7d5c4644-5f5n9 | 11,993 |
| task-api-5b7d5c4644-tg2sp | 8,065 |
| task-api-5b7d5c4644-5dqvd | 6,216 |

All four replicas received application traffic.

Prometheus extrapolates counter increases over the selected
time window. The load generator provides the exact request
counts for the experiment.

### Availability and alerting

The existing availability rule triggers when fewer than two
application targets are healthy for one minute.

```promql
ALERTS{
  alertname="TaskAPIReplicaUnavailable",
  alertstate="firing"
}
```

No firing availability alert was observed during the experiment.

The three application alert rules were healthy and inactive
when checked after recovery.

The existing Grafana queries support dynamic replica counts
and per-pod traffic analysis.

The standard observability validation script contains checks
that expect exactly two replicas. Run it before the load test
or after the deployment has returned to its baseline.

## 10. Evidence

The following files contain the recorded experiment results.

| Evidence | Content |
|---|---|
| [Scaling chart](../../docs/evidence/hpa/hpa-scaling.png) | CPU utilization and replica evolution |
| [Scaling CSV](../../docs/evidence/hpa/scaling-20261216T004407Z.csv) | Timestamped autoscaling metrics |
| [Observation log](../../docs/evidence/hpa/observation-20261216T004407Z.log) | Pod status, CPU usage and HPA details |
| [Load test log](../../docs/evidence/hpa/load-test.log) | Individual worker results |
| [Scaling events](../../docs/evidence/hpa/scaling-events.txt) | Kubernetes rescaling events |
| [Final HPA status](../../docs/evidence/hpa/final-hpa.txt) | Autoscaler configuration and final conditions |
| [Final deployment](../../docs/evidence/hpa/final-deployment.txt) | Deployment availability after recovery |

### Regenerate the chart

The chart was generated with Python 3 and Matplotlib 3.9.4.

To reproduce the recorded chart:

```bash
python3 monitoring/scripts/plot-hpa.py \
  docs/evidence/hpa/scaling-20261216T004407Z.csv \
  docs/evidence/hpa/load-test.log \
  docs/evidence/hpa/hpa-scaling.png
```

For a new experiment, provide the corresponding observation CSV
and load test log as input arguments.

## 11. Troubleshooting

| Symptom | Verification |
|---|---|
| CPU target displays `<unknown>` | Check Metrics Server and `kubectl top pods` |
| No scale-up occurs | Check CPU utilization, resource requests and HPA events |
| Traffic reaches a single replica | Check the Service endpoints and generator target |
| Replicas remain above two | Check active traffic and scale-down stabilization |
| Load generator fails | Inspect the Job logs and pod events |
| Pods remain Pending | Check node resources and scheduling events |

Useful diagnostic commands:

```bash
kubectl get apiservice v1beta1.metrics.k8s.io
kubectl -n kube-system logs deployment/metrics-server
kubectl -n task-api top pods
kubectl -n task-api describe hpa task-api
kubectl -n task-api get endpointslice \
  -l kubernetes.io/service-name=task-api
kubectl -n monitoring describe job task-api-load-test
```

Check resource metrics and traffic distribution before adjusting
the CPU target.

## 12. Cleanup

Collect the experiment evidence before removing the resources.

The following commands target the local `st2dce-dev` cluster.
They remove the load generator and autoscaler and restore the
standard two-replica application configuration.

### Remove the load generator

```bash
kubectl --context kind-st2dce-dev \
  -n monitoring delete job task-api-load-test \
  --ignore-not-found
```

### Disable autoscaling

```bash
kubectl --context kind-st2dce-dev delete \
  -k k8s/bonus/hpa --ignore-not-found

kubectl --context kind-st2dce-dev \
  -n task-api scale deployment/task-api --replicas=2

kubectl --context kind-st2dce-dev \
  -n task-api rollout status deployment/task-api
```

### Remove Metrics Server

Only perform this step if Metrics Server was installed exclusively
for this experiment and no other workload depends on it.

Removing Metrics Server disables the resource Metrics API and
`kubectl top` until it is installed again.

```bash
kubectl --context kind-st2dce-dev delete \
  -k k8s/bonus/metrics-server --ignore-not-found
```

### Verify cleanup

```bash
kubectl -n task-api get hpa
kubectl -n task-api get deployment task-api
kubectl -n task-api get pods
```

Expected results:

- No Task API HPA.
- Two available Task API replicas.
- One ready PostgreSQL replica.

The application, database, monitoring stack and Terraform
environment remain available.

For complete environment destruction, follow the
[root README](../../README.md#destroy).