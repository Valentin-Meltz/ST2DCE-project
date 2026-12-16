# ST2DCE Project

End-to-end DevOps project: a small REST API (Node.js + PostgreSQL) built, tested,
containerized, deployed on Kubernetes, provisioned with Terraform and monitored.

## Video demonstration

[Watch the project demonstration](VIDEO_URL)

## Individual contribution statements

### Paul Monie

Paul was responsible for version control, collaboration, CI/CD
and containerization (R1, R2 and R3). He established the repository
structure and branching strategy, implemented the GitHub Actions
pipeline, integrated automated testing, linting and security scans,
and developed the Docker configuration for building and publishing
the application image.

### Valentin Meltz

Valentin was responsible for Kubernetes deployment and Infrastructure
as Code (R4 and R5). He implemented the Kubernetes manifests,
configured application and database resources, and developed
the Terraform infrastructure. He also automated the provisioning,
deployment, testing and destruction of ephemeral environments.

### Enzo Guignabert

Enzo was responsible for observability and incident management
(R6 and R7). He deployed the monitoring stack, configured dashboards,
alerting rules and service-level objectives, and conducted controlled
incident exercises. He also reviewed and extended the existing
documentation and reproducibility procedures (R8), contributed to
the Horizontal Pod Autoscaler bonus and its load-testing experiment,
and prepared the final project submission.

## Generative AI usage declaration

The team retained responsibility for the entire project.

## Repository layout

| Path          | Content                                         |
| ------------- | ----------------------------------------------- |
| `app/`        | Application source code (see `app/README.md`)   |
| `k8s/`        | Kubernetes manifests (Kustomize)                |
| `infra/`      | Terraform                                       |
| `monitoring/` | Dashboards, alert rules, Prometheus/Loki config |
| `docs/`       | Architecture, runbook, incident, postmortem     |

## Architecture

The project covers the complete application lifecycle, from
source code integration to deployment, monitoring and incident
response.

```mermaid
flowchart TD
    DEV[Developer] --> GH[GitHub repository]
    GH --> CI[GitHub Actions]

    CI --> CHECKS[Build, tests, lint and security scans]
    CHECKS --> IMAGE[Docker image]
    IMAGE --> GHCR[GitHub Container Registry]

    TF[Terraform] --> KIND
    LOCAL[Local Docker build] --> API
    GHCR --> API

    subgraph KIND["Kubernetes cluster - kind"]
        subgraph APP["task-api namespace"]
            SVC[Task API Service]
            API[Task API Deployment - 2 replicas]
            DB[PostgreSQL StatefulSet]
            PVC[Persistent Volume Claim]

            SVC --> API
            API --> DB
            DB --> PVC
        end

        subgraph MON["monitoring namespace"]
            PROM[Prometheus]
            GRAF[Grafana]
            ALERT[Alertmanager]
            ALLOY[Grafana Alloy]
            LOKI[Loki]

            PROM --> ALERT
            GRAF --> PROM
            GRAF --> LOKI
            ALLOY --> LOKI
        end

        PROM -->|Scrape metrics| API
        API -->|JSON logs| ALLOY
    end

    USER[Client] -->|HTTP| SVC
```

| Component | Responsibility |
|---|---|
| GitHub Actions | Continuous integration, security checks and automated deployment |
| Docker and GHCR | Container image build, storage and versioning |
| Terraform | Cluster provisioning, namespace and database Secret management |
| Kubernetes and Kustomize | Application deployment and configuration |
| PostgreSQL | Persistent application data |
| Prometheus | Metrics collection and alert evaluation |
| Grafana | Dashboards and log exploration |
| Alertmanager | Alert management |
| Alloy and Loki | Centralized log collection and storage |

The local environment builds and loads the application image
directly into kind. The main branch pipeline publishes images
to GHCR using immutable commit SHA tags and tests the deployment
on an ephemeral cluster.

The monitoring stack is installed separately using Helm.

Further documentation:

- [Application and REST API](app/README.md)
- [Monitoring and observability](monitoring/README.md)
- [Incident response runbook](docs/runbook.md)
- [Incident timeline](docs/incident-timeline.md)
- [Blameless postmortem](docs/postmortem.md)

## Branching strategy

- `main` is protected: changes land only through reviewed pull requests.
- Work happens on short-lived branches named `feature/<topic>`, `fix/<topic>` or `docs/<topic>`.
- Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/) (`feat:`, `fix:`, `test:`, `docs:`, `ci:`, `chore:`).

## Kubernetes deployment

### What is deployed

```
                Service "task-api" (ClusterIP, port 80 -> 3000)
                    | selector app=task-api, ready pods only
                    v
Deployment "task-api" (2 pods) --envFrom--> ConfigMap "task-api-config-<hash>"
                    |            --env-----> Secret "task-api-db" (password)
                    | postgres:5432
                    v
Service "postgres" (headless) --> StatefulSet "postgres" (1 pod) --> PVC data-postgres-0
```

| Requirement                 | Where                                                                                     |
| --------------------------- | ----------------------------------------------------------------------------------------- |
| Deployment, Service         | `k8s/deployment.yaml`, `k8s/service.yaml`, `k8s/postgres.yaml`                            |
| ConfigMap                   | `configMapGenerator` in `k8s/kustomization.yaml` (a change triggers a rolling update)     |
| Secret                      | `task-api-db`, created by Terraform (`infra/main.tf`) with a generated password. Never committed |
| Liveness / readiness probes | `/health` (no DB check, restart on failure) and `/ready` (DB check, removed from Service) |
| Requests and limits         | Both containers                                                                           |
| 2 replicas, rolling update  | `replicas: 2`, `maxSurge: 1`, `maxUnavailable: 0`: never fewer than 2 ready pods          |
| Graceful shutdown           | `SHUTDOWN_DELAY_MS=5000`, `terminationGracePeriodSeconds: 20`                             |
| Hardening                   | Non-root, read-only root filesystem, no capabilities, no service account token            |
| Traceability                | Image tag = full commit SHA (`images:` in `kustomization.yaml`), `kubernetes.io/change-cause` annotation, `/health` and `app_info` show the SHA |

### Deploy locally

The following procedure creates a local development environment
from a clean checkout, deploys Task API and PostgreSQL, installs
the monitoring stack and verifies the deployment.

All commands are run from the repository root unless stated otherwise.

#### Prerequisites

- Git and Bash
- Docker with a running Docker daemon
- [kind](https://kind.sigs.k8s.io/)
- kubectl with built-in Kustomize support
- Terraform >= 1.10
- Helm
- Python 3
- curl, jq, lsof and base64

An internet connection is required to download container images,
Terraform providers and Helm charts.

The following local ports must be available:

| Port | Usage |
|---|---|
| 18080 | API smoke test (temporary) |
| 8080 | Task API |
| 9090 | Prometheus |
| 3000 | Grafana |
| 9093 | Alertmanager |
| 3100 | Loki gateway |

For application development, local execution and API documentation,
see [app/README.md](app/README.md).

#### 1. Clone the repository

```bash
git clone https://github.com/Valentin-Meltz/ST2DCE-project.git
cd ST2DCE-project
```

Check that Docker is running and that the development cluster
name is available.

```bash
docker info
kind get clusters
```

A clean deployment requires the `st2dce-dev` cluster name to be
available. If an environment already exists, manage it from the
checkout that owns its Terraform state.

#### 2. Provision and deploy

In terminal 1, run:

```bash
./infra/env.sh up dev
```

This command:

- Initializes Terraform and selects the `dev` workspace.
- Creates the `st2dce-dev` kind cluster.
- Creates the `task-api` namespace and database Secret.
- Builds the application image from the working tree.
- Loads the image into kind.
- Applies the Kubernetes manifests using Kustomize.
- Waits for PostgreSQL and Task API to complete their rollouts.

Expected output:

```text
Environment 'dev' is up (cluster st2dce-dev, namespace task-api).
```

Terraform generates a dedicated kubeconfig for the environment.
Use it in every terminal involved in the deployment and monitoring
procedure.

```bash
export KUBECONFIG="$PWD/infra/kubeconfig-st2dce-dev"
kubectl config current-context
```

Expected context:

```text
kind-st2dce-dev
```

Stop here if the context differs. The monitoring scripts explicitly
target this development cluster.

#### 3. Verify the deployment

In terminal 1, run:

```bash
kubectl -n task-api get deployments,statefulsets,pods,services,pvc
./infra/env.sh test dev
```

Expected results:

- Two available Task API replicas.
- One ready PostgreSQL replica.
- A bound PostgreSQL persistent volume claim.
- A successful smoke test.

The smoke test checks database connectivity, verifies the deployed
application version and creates, reads and deletes a task.

```text
Smoke test passed.
```

For additional diagnostics:

```bash
./infra/env.sh status dev
```

#### 4. Install the monitoring stack

In terminal 1, run:

```bash
./monitoring/scripts/install.sh
```

The installation deploys Prometheus, Grafana, Alertmanager,
Loki and Alloy using the chart versions pinned in
[monitoring/versions.env](monitoring/versions.env).

It also installs the ServiceMonitor, alert rules, Grafana
datasource and application dashboard.

Expected output:

```text
INSTALLATION COMPLETED
```

Check the monitoring workloads:

```bash
kubectl -n monitoring get pods
```

Wait for the monitoring components to become ready before continuing.

#### 5. Access the application and monitoring interfaces

Open terminal 2 at the repository root and run:

```bash
export KUBECONFIG="$PWD/infra/kubeconfig-st2dce-dev"
./monitoring/scripts/port-forward.sh
```

Keep this terminal running throughout the validation procedure.

| Component | Address |
|---|---|
| Task API | http://localhost:8080/tasks |
| Health check | http://localhost:8080/health |
| Readiness check | http://localhost:8080/ready |
| Application metrics | http://localhost:8080/metrics |
| Prometheus | http://localhost:9090 |
| Grafana | http://localhost:3000 |
| Alertmanager | http://localhost:9093 |
| Loki API | http://localhost:3100 |

Grafana credential retrieval and dashboard access are documented
in [monitoring/README.md](monitoring/README.md#5-accessing-the-stack).

#### 6. Generate traffic and validate observability

Open terminal 3 at the repository root and run:

```bash
export KUBECONFIG="$PWD/infra/kubeconfig-st2dce-dev"
./monitoring/scripts/traffic.sh
```

Keep this terminal running. The traffic generator sends HTTP
requests through the internal Kubernetes Service.

Allow Prometheus and Loki to collect several samples before
running the validation script in terminal 1:

```bash
./monitoring/scripts/validate.sh
```

Expected results for the standard two-replica deployment:

```text
Passed: 22
Failed: 0
Total: 22
ALL CHECKS PASSED
```

If metrics or logs are still missing immediately after installation,
keep traffic running, wait for additional collection cycles and
repeat the validation.

Open the **Task API Observability** dashboard in Grafana.

In Prometheus, verify that both application targets are healthy:

```promql
sum(up{namespace="task-api",service="task-api"})
```

Expected value: `2`.

In Grafana Explore, select the Loki datasource and run:

```logql
{namespace="task-api",app="task-api"} | json
```

The result should contain structured application logs.

See [monitoring/README.md](monitoring/README.md) for dashboard
details, alert definitions, SLI/SLO calculations and additional
log queries.

#### 7. Controlled incident exercise

The development environment supports controlled error and latency
injection.

Follow the
[controlled incident procedure](monitoring/README.md#11-controlled-incident-exercise)
and the [runbook](docs/runbook.md) to reproduce an incident,
observe firing alerts, recover the application and verify its health.

The documented incident is available in:

- [Incident timeline](docs/incident-timeline.md)
- [Blameless postmortem](docs/postmortem.md)
- [Incident evidence](docs/evidence/incident-001/)
- [Availability alert test](docs/evidence/availability-test/)

#### 8. Stop the local processes

Once validation is complete:

1. Press `Ctrl+C` in terminal 3 to stop synthetic traffic.
2. Press `Ctrl+C` in terminal 2 to stop all port-forwards.
3. Return to terminal 1 and follow the [Destroy](#destroy)
   procedure to remove the development environment.

### Deploy a new version, roll back

1. Commit, then run `infra/env.sh up dev` again. Terraform has nothing to change, the image is rebuilt
   with the new commit SHA as tag and `kubectl apply` starts a rolling update. Uncommitted changes in
   `app/` give a `<sha>-dirty` tag, so `/health` never claims a commit it does not run.
2. On `main`, the CI pushes `ghcr.io/valentin-meltz/task-api:<commit-sha>`. To deploy that exact image,
   set `newTag` in `k8s/kustomization.yaml` and run `kubectl apply -k k8s/`, then
   `kubectl -n task-api annotate deployment/task-api --overwrite kubernetes.io/change-cause="deploy <sha>"`.
   The annotation is what `kubectl rollout history` shows.
3. To roll back: `kubectl -n task-api rollout undo deployment/task-api` (or `--to-revision=<n>`).

#### Destroy

The development environment is ephemeral and can be removed
using the same Terraform workspace that provisioned it.

> [!WARNING]
> Destroying the `st2dce-dev` cluster permanently removes all
> resources inside it, including PostgreSQL data, monitoring
> workloads, collected metrics and centralized logs.
> Export any evidence or data that must be retained beforehand.

#### 1. Stop local processes

Before destroying the environment:

- Stop the traffic generator with `Ctrl+C`.
- Stop the monitoring port-forwards with `Ctrl+C`.
- Stop any additional port-forward or load-testing processes.

#### 2. Verify the target environment

From the repository root, using the checkout that originally
provisioned the environment, run:

```bash
terraform -chdir=infra workspace show
terraform -chdir=infra output -raw cluster_name
echo
kind get clusters
```

The selected Terraform workspace must be `dev` and the target
cluster must be `st2dce-dev`.

Stop the procedure if these values differ from the intended
environment.

#### 3. Destroy the environment

```bash
./infra/env.sh down dev
```

The script selects the development workspace, destroys the
Terraform-managed resources, removes the dedicated kubeconfig
and deletes the development workspace.

Expected output:

```text
Environment 'dev' destroyed.
```

Remove the temporary kubeconfig override from the current shell:

```bash
unset KUBECONFIG
```

#### 4. Verify cleanup

```bash
kind get clusters
terraform -chdir=infra workspace list
test ! -e infra/kubeconfig-st2dce-dev && echo "Kubeconfig removed."
```

Expected results:

- `st2dce-dev` is absent from the kind cluster list.
- `dev` is absent from the Terraform workspace list.
- The dedicated kubeconfig file has been removed.
- The Terraform workspace has returned to `default`.

Locally cached container images and downloaded Terraform
providers may remain available for subsequent deployments.

#### 5. Rebuild from scratch

To verify reproducibility, follow the
[local deployment procedure](#deploy-locally) from a fresh clone.

The environment can be provisioned again without manually
creating Kubernetes namespaces, database credentials,
ConfigMaps or persistent volumes.

A successful reconstruction must produce:

- A ready Kubernetes cluster.
- Two available Task API replicas.
- One ready PostgreSQL replica.
- A successful application smoke test.
- A functional monitoring stack.
- All 22 observability checks passing.

## Infrastructure as Code (Terraform)

### What Terraform manages

```
infra/ (Terraform, one workspace = one environment)        k8s/ (Kustomize, applied by infra/env.sh)
  kind_cluster "st2dce-<env>" --> kubeconfig file             Deployment, Services, StatefulSet,
  kubernetes_namespace_v1 "task-api" (Pod Security: restricted)  ConfigMap
  random_password --> kubernetes_secret_v1 "task-api-db"  <-- read by the app and PostgreSQL
```

| File                       | Content                                                                                       |
| -------------------------- | --------------------------------------------------------------------------------------------- |
| `infra/versions.tf`        | Terraform and provider versions (`tehcyx/kind`, `hashicorp/kubernetes`, `hashicorp/random`), backend |
| `infra/main.tf`            | Cluster, namespace, password and Secret. The kubernetes provider uses the certificates of the new cluster, never a kubeconfig context |
| `infra/variables.tf`       | `cluster_name_prefix`, `node_image` (Kubernetes version, pinned by digest), `worker_nodes`, `namespace` |
| `infra/outputs.tf`         | `environment`, `cluster_name`, `kube_context`, `kubeconfig_path`, `api_endpoint`, `namespace`, `db_secret_name` |
| `infra/.terraform.lock.hcl`| Exact provider versions and checksums (Linux, macOS, Windows), committed                      |
| `infra/env.sh`             | Ephemeral environment lifecycle: `up`, `test`, `status`, `down`                               |

Variables can be overridden without editing the code, for example `TF_VAR_worker_nodes=2 infra/env.sh up dev`.
kind cannot modify a cluster: changing `node_image` or `worker_nodes` on an existing environment
replaces the cluster (the plan shows `-/+`), and the database with it.

### Terraform state

The state uses the **local backend, one workspace per environment**:
`infra/terraform.tfstate.d/<env>/terraform.tfstate`. The workspace name is the environment name
(`dev`, `pr-12`…) and gives the cluster name (`st2dce-<env>`), so several environments can exist side by
side, each with its own state.

- **Why local.** A kind cluster only exists on the machine (or CI runner) that created it. A remote state
  would describe a cluster nobody else can reach. The state is created and deleted with the cluster:
  `infra/env.sh down` destroys the resources, then deletes the workspace.
- **It holds secrets.** The state contains the database password and the cluster admin key. It is
  gitignored (`*.tfstate`, `kubeconfig*`), never uploaded as a CI artifact, and the CI creates and
  destroys an environment in the same job, so the state never leaves the runner.
- **For a shared cloud cluster**, switch to the remote backend shown in `infra/versions.tf` (S3 with
  `use_lockfile` for locking; GCS and azurerm work the same way): the team and the pipeline then share one
  state, and `terraform plan` shows the real drift.
- **One owner per resource.** The namespace and the Secret belong to Terraform: create or delete them
  only through `infra/env.sh` / Terraform, never with `kubectl create|delete namespace`.

### In the pipeline

| Job              | When              | What it does                                                                              |
| ---------------- | ----------------- | ----------------------------------------------------------------------------------------- |
| `terraform`      | Every PR and push | `fmt -check`, `init -lockfile=readonly`, `validate`, `plan` of the environment (`pr-<n>` or `main`); the plan is shown in the job summary |
| `ephemeral-env`  | Every PR          | `infra/env.sh up pr-<n>` (image built in the job and loaded into kind, no registry), smoke test, `status` on failure, `down` with `if: always()` so the environment is destroyed even when a step fails or the run is cancelled |
| `deploy`         | Push to `main`    | Deploys the image pushed to GHCR to a throwaway kind cluster and smoke-tests it            |

### Troubleshooting

- `infra/env.sh status <env>` shows nodes, resources, rollout history, events and logs.
- A cluster deleted outside Terraform (`kind delete cluster`, Docker reset) is detected by
  `infra/env.sh down`, which removes it from the state instead of failing, then cleans up.

## Horizontal Pod Autoscaler and load testing (Bonus)

Task API supports automatic horizontal scaling based on CPU
utilization through the Kubernetes Horizontal Pod Autoscaler
(HPA) and Metrics Server.

The optional configuration maintains between two and four
application replicas, with a CPU utilization target of 60%.

### Experimental results

A 120-second load test was performed using eight concurrent
workers running inside the Kubernetes cluster.

![Task API horizontal autoscaling](docs/evidence/hpa/hpa-scaling.png)

| Metric | Observed result |
|---|---:|
| Successful HTTP requests | 35,851 |
| Failed HTTP requests | 0 |
| Average throughput | 298.76 requests/s |
| Peak CPU utilization | 136% of CPU request |
| Initial replicas | 2 |
| Maximum available replicas | 4 |
| Final available replicas | 2 |
| Scale-up time to four replicas | 45 seconds |
| Recovery time after traffic stopped | 119 seconds |

The HPA automatically increased application capacity from
two to four replicas and progressively returned to two
after traffic stopped.

Prometheus confirmed that all four replicas received traffic
and that at least two application targets remained healthy
throughout the observed experiment.

No manual scaling operation was required.

### Reproduce the experiment

The autoscaling configuration is deployed independently
from the standard application manifests.

The following resources provide the installation procedure,
load testing methodology, recorded results and cleanup
instructions:

- [HPA setup and complete experiment](k8s/bonus/README.md)
- [Autoscaling policy](k8s/bonus/hpa/hpa.yaml)
- [Kubernetes load testing Job](k8s/bonus/hpa/load-test.yaml)
- [Automated observation script](monitoring/scripts/observe-hpa.sh)
- [Experimental evidence and raw measurements](docs/evidence/hpa/)

## Hybrid and multi-cloud

The design keeps what depends on the platform out of the application manifests:

- **Portable as is.** The manifests only use core Kubernetes APIs (Deployment, StatefulSet, Service,
  ConfigMap, Secret) with no cloud-specific annotation. The image is an OCI image in a public registry,
  identified by its commit SHA, so every cluster runs exactly the same artifact. All configuration comes
  from the environment, so moving the app only changes values, never code.
- **Platform-specific, isolated.** The cluster itself is provisioned by Terraform (`infra/`): kind
  locally, EKS/GKE/AKS in a cloud, or k3s/RKE2/OpenShift on premises, all exposing the same outputs
  (kubeconfig, namespace). Differences between clusters go into one Kustomize overlay per target
  (`k8s/overlays/<cluster>`): StorageClass, replica count, exposure (Ingress/Gateway with a cloud load
  balancer, MetalLB on premises).
- **State.** The API is stateless and can run anywhere. The database is the hard part: in a cloud,
  replace the in-cluster StatefulSet with a managed database (RDS, Cloud SQL, Azure Database for
  PostgreSQL), which only changes `DB_HOST` and `DB_SSL` in the overlay. The password then comes from
  the cloud secret manager through the External Secrets Operator instead of a manual Secret. In a hybrid
  setup, one site holds the primary database and the other reaches it over a VPN or interconnect, or
  runs a read replica.
- **Delivery and traffic.** The pipeline (or Argo CD with an ApplicationSet) deploys the same SHA to
  each cluster's overlay. A global DNS load balancer (Route 53, Cloud DNS, Azure Traffic Manager)
  health-checks `/ready` on each cluster and fails over when one is unhealthy.
- **Observability.** Each cluster runs its own Prometheus with a `cluster` label and sends metrics
  (remote write, Thanos or Mimir) and logs (Loki) to a central place, so dashboards and alerts cover all sites.
