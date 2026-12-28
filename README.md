<p align="center">
  <a href="docs/architecture-compact.png" title="Open the full-resolution diagram">
    <img src="docs/architecture-compact.png" alt="PetClinic DevOps architecture (compact): GitHub Actions CI pipeline (Gitleaks, tests + SonarCloud, Buildx + Trivy, GHCR, deploy job) commits a new image tag to the Helm chart, Argo CD syncs it to Kubernetes (Deployment, Service, PostgreSQL, Prometheus, Grafana); Terraform provisions AWS (VPC, ECR, Secrets Manager); a smoke test auto-rolls back broken releases with git revert." width="100%">
  </a>
</p>

<p align="center"><sub>Click the diagram to zoom in · editable source: <a href="docs/architecture-compact.svg"><code>docs/architecture-compact.svg</code></a></sub></p>

<div align="center">

# PetClinic DevOps

**From `git push` to Kubernetes — scanned, tested, quality-gated, GitOps-delivered & self-healing.**

[![CI](https://github.com/rehamsamirM/petclinic-devops/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/rehamsamirM/petclinic-devops/actions/workflows/ci.yml)
[![Quality Gate Status](https://sonarcloud.io/api/project_badges/measure?project=rehamsamirM_petclinic-devops&metric=alert_status)](https://sonarcloud.io/project/overview?id=rehamsamirM_petclinic-devops)
[![License: Apache 2.0](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE.txt)

![Java](https://img.shields.io/badge/Java-17-ED8B00?logo=openjdk&logoColor=white)
![Spring Boot](https://img.shields.io/badge/Spring%20Boot-4.2-6DB33F?logo=springboot&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-Buildx-2496ED?logo=docker&logoColor=white)
![Kubernetes](https://img.shields.io/badge/Kubernetes-Deployment-326CE5?logo=kubernetes&logoColor=white)
![Helm](https://img.shields.io/badge/Helm-Chart-0F1689?logo=helm&logoColor=white)
![Argo CD](https://img.shields.io/badge/Argo%20CD-GitOps-EF7B4D?logo=argo&logoColor=white)
![Terraform](https://img.shields.io/badge/Terraform-AWS-7B42BC?logo=terraform&logoColor=white)
![Prometheus](https://img.shields.io/badge/Prometheus-Metrics-E6522C?logo=prometheus&logoColor=white)
![Grafana](https://img.shields.io/badge/Grafana-Dashboards-F46800?logo=grafana&logoColor=white)

</div>

## Architecture

The diagram at the top is the quick overview. This is the detailed version:

<p align="center">
  <a href="docs/architecture.png" title="Open the full-resolution diagram">
    <img src="docs/architecture.png" alt="PetClinic DevOps architecture (detailed): GitHub Actions CI pipeline (Gitleaks, tests + SonarCloud, Docker Buildx + Trivy, GHCR, deploy job) commits a new image tag to the Helm chart, Argo CD syncs it to Kubernetes (Deployment, Service, PostgreSQL, Prometheus, Grafana); Terraform provisions AWS (VPC, ECR, Secrets Manager); a smoke test auto-rolls back broken releases with git revert." width="100%">
  </a>
</p>

<p align="center"><sub>Click the diagram to zoom in · editable source: <a href="docs/architecture.svg"><code>docs/architecture.svg</code></a></sub></p>

---

**PetClinic DevOps** is an end-to-end DevOps delivery of [Spring PetClinic](https://github.com/spring-projects/spring-petclinic) (Spring Boot 4.2, Java 17, Maven).
Every push to `main` goes through a security-first CI pipeline on **GitHub Actions**, produces an immutable container image in **GHCR**, and is rolled out to **Kubernetes** through **GitOps** (Helm + Argo CD). A smoke test verifies every release and **automatically reverts it** if anything is broken — while **Prometheus** and **Grafana** expose what the application is doing.

| Area | Tools | Where |
| --- | --- | --- |
| CI/CD pipeline | GitHub Actions — `secrets-scan` → `test` → `image` → `deploy` | [`.github/workflows/ci.yml`](.github/workflows/ci.yml) |
| Secret scanning | Gitleaks v8.24.0 | CI job `secrets-scan` |
| Tests & code quality | `./mvnw -B verify` + SonarCloud Quality Gate | CI job `test` |
| Container build | Multi-stage Dockerfile (`eclipse-temurin:17-jdk` → `17-jre`, non-root UID `10001`) + Docker Buildx with GitHub Actions cache | [`Dockerfile`](Dockerfile) |
| Image security | Trivy v0.69.3 — fails on `CRITICAL` / `HIGH` vulnerabilities | CI job `image` |
| Registry | GitHub Container Registry, image tagged with the commit SHA | `ghcr.io/rehamsamirm/petclinic:<sha>` |
| GitOps delivery | Helm chart + Argo CD Application (`automated`, `prune`, `selfHeal`) | [`helm/petclinic/`](helm/petclinic), [`argocd/app.yaml`](argocd/app.yaml) |
| Runtime | Kubernetes `Deployment` + `Service`, PostgreSQL profile, startup/readiness probes | [`helm/petclinic/templates/app.yaml`](helm/petclinic/templates/app.yaml) |
| Observability | Micrometer Prometheus registry, `/actuator/prometheus`, scrape annotations, Grafana dashboards | [`pom.xml`](pom.xml), Helm template |
| Infrastructure as Code | Terraform → AWS: VPC, ECR (scan on push, keep 10 images), Secrets Manager | [`terraform/`](terraform) |
| Release verification | Smoke test with automatic `git revert` rollback | [`scripts/smoke-test.sh`](scripts/smoke-test.sh) |

---

## CI/CD Pipeline (GitHub Actions)

Workflow: [`.github/workflows/ci.yml`](.github/workflows/ci.yml)

**Triggers**
- `push` to `main` — paths `helm/**`, `terraform/**`, `docs/**` and `**.md` are ignored (the bot's own `Deploy <sha>` commit only touches the Helm values, so it never re-triggers CI).
- `pull_request` — the full pipeline runs to validate changes before merge.

| # | Job | What it does | Fails the build when… |
| --- | --- | --- | --- |
| 1 | `secrets-scan` | Runs **Gitleaks** over the repository | A secret, password, API key or token is detected |
| 2 | `test` | Runs `./mvnw -B verify`, analyzes with **SonarCloud** (`rowida2` org, project `rehamsamirM_petclinic-devops`) and waits for the quality gate | Tests fail or the SonarCloud quality gate fails |
| 3 | `image` | Builds the image with **Docker Buildx** (GitHub Actions cache), scans it with **Trivy** (`--severity CRITICAL,HIGH --exit-code 1`), then pushes `ghcr.io/rehamsamirm/petclinic:<commit-sha>` on `main` | Trivy finds a CRITICAL or HIGH vulnerability |
| 4 | `deploy` | Updates the image tag in `helm/petclinic/values.yaml`, then `github-actions[bot]` commits `Deploy <sha>` and pushes to `main` | Never — this is the GitOps hand-off to Argo CD (runs on `main` only) |

**Job ordering:** `secrets-scan` → `test` → `image` → `deploy` (`needs:`). Any failing gate stops the release before a vulnerable or unapproved image reaches the cluster.

**Gates in action — verified on real runs:**

| Scenario | Evidence | Result |
| --- | --- | --- |
| Broken code pushed | Commit `6e64044` *“Break owners page on purpose”* → workflow run #1 failed in the `test` job | ❌ Pipeline failed before any image was built; fix reverted in `3b798e6` |
| Vulnerable base image | Commit `251859f` *“Fix vulnerabilities found by Trivy”* (runtime `apt-get upgrade` + `tomcat.version` `11.0.29`) | ❌ Run #4 failed at `Trivy scan` → ✅ passed after the fix |
| Bad release tag | Commit `801206e` *“Release a broken version”* (`tag: "bad-release"`) → reverted in `2dee104` | ❌ Smoke test failed → tag restored → Argo CD rolled back |

---

## GitOps Delivery (Helm + Argo CD + Kubernetes)

1. The `deploy` job pushes a commit that changes only the image tag in [`helm/petclinic/values.yaml`](helm/petclinic/values.yaml):
   ```yaml
   image:
     repository: ghcr.io/rehamsamirm/petclinic
     tag: "<commit-sha>"   # updated automatically by CI
   replicas: 1
   ```
2. **Argo CD** watches `main` → `helm/petclinic` through the Application in [`argocd/app.yaml`](argocd/app.yaml) and syncs automatically (`prune: true`, `selfHeal: true`).
3. The chart deploys a `Deployment` + `Service` into the `default` namespace:
   - `SPRING_PROFILES_ACTIVE=postgres`, `POSTGRES_URL=jdbc:postgresql://postgres:5432/petclinic`, `POSTGRES_USER=petclinic`
   - `POSTGRES_PASS` comes from the Kubernetes Secret `db-secret` (key `password`) — **never from Git**
   - `startupProbe` and `readinessProbe` on `/actuator/health`
   - Prometheus scrape annotations (`prometheus.io/scrape=true`, `path=/actuator/prometheus`, `port=8080`) and HTTP histogram metrics enabled
   - `Service` `petclinic`: port `80` → `targetPort: 8080`

> **Plain manifests:** [`k8s/db.yml`](k8s/db.yml) and [`k8s/petclinic.yml`](k8s/petclinic.yml) are standalone YAML manifests (PostgreSQL + service-binding variant with `/livez` probes) kept for manual cluster experiments. The GitOps path uses the Helm chart.

---

## Infrastructure as Code (Terraform → AWS)

| File | Resource | Highlights |
| --- | --- | --- |
| [`terraform/main.tf`](terraform/main.tf) | `aws_vpc.main` | CIDR `10.0.0.0/16`, tagged `petclinic`; AWS provider |
| [`terraform/registry.tf`](terraform/registry.tf) | `aws_ecr_repository.app` + `aws_ecr_lifecycle_policy.keep10` | `scan_on_push = true`; expires everything beyond the **10 newest images** |
| [`terraform/secrets.tf`](terraform/secrets.tf) | `random_password.db` + `aws_secretsmanager_secret.db` (`petclinic/db-password`) | 20-character generated password stored in **Secrets Manager** |

```bash
cd terraform
terraform init
terraform plan
terraform apply
```

> **Scope note:** the current Terraform configuration provisions the AWS foundation (network, container registry, DB secret). The Kubernetes cluster, PostgreSQL and the app itself are managed separately; the AWS provider uses your local credentials and state is kept local (configure a remote backend before team use).

---

## Smoke Test & Auto-Rollback

[`scripts/smoke-test.sh`](scripts/smoke-test.sh) verifies a release after Argo CD has picked it up:

1. Reads the expected image tag from `helm/petclinic/values.yaml`.
2. Hard-refreshes the Argo CD Application (`kubectl annotate application petclinic -n argocd argocd.argoproj.io/refresh=hard --overwrite`).
3. Waits up to **5 minutes** for `deployment/petclinic` to run the new tag.
4. Waits for `kubectl rollout status --timeout=420s`, port-forwards `service/petclinic` to `localhost:8099`, then checks:
   - `GET /actuator/health`
   - `GET /owners?lastName=`
5. **If any check fails:** `git revert HEAD --no-edit && git push` → the revert changes the tag back → Argo CD self-heals to the previous healthy release.

```bash
./scripts/smoke-test.sh
# → SMOKE TEST PASSED   (or: SMOKE TEST FAILED, rolling back)
```

**Requirements:** `kubectl` pointing at the cluster where Argo CD manages the `petclinic` Application, `bash` + `curl`, and push access to the repo (the script pushes the revert commit on failure).

---

## Observability

<p align="center">
  <img src="docs/screenshots/grafana-dashboard.png" alt="Grafana dashboard Petclinic-Dashboard showing CPU usage, JVM memory used, HTTP error rate and p95 latency" width="100%">
</p>

<p align="center"><sub>Grafana dashboard <code>Petclinic-Dashboard</code> — CPU usage, JVM memory, HTTP error rate and p95 latency (last 15 minutes)</sub></p>

- `micrometer-registry-prometheus` (runtime scope in [`pom.xml`](pom.xml)) makes Spring Boot Actuator expose **`/actuator/prometheus`**.
- HTTP request histograms are enabled with `MANAGEMENT_METRICS_DISTRIBUTION_PERCENTILESHISTOGRAM_HTTP_SERVER_REQUESTS=true` so Grafana can show latency percentiles, not just averages.
- Pod annotations let Prometheus discover and scrape every `petclinic` pod on port `8080`.
- `/actuator/health` doubles as the Kubernetes probe endpoint and the first smoke-test check.

Example Prometheus scrape job (for a Prometheus outside the cluster):

```yaml
scrape_configs:
  - job_name: petclinic
    metrics_path: /actuator/prometheus
    static_configs:
      - targets: ["petclinic.default.svc:80"]
```

> `application.properties` keeps the upstream demo setting `management.endpoints.web.exposure.include=*`; restrict the exposed endpoints before running this in production.

---

## Repository Structure

```text
petclinic-devops/
├── .github/workflows/ci.yml      # 4-job CI/CD pipeline: secrets-scan → test → image → deploy
├── Dockerfile                    # multi-stage build, non-root runtime (UID 10001)
├── docker-compose.yml            # MySQL / PostgreSQL containers for local runs
├── argocd/app.yaml               # Argo CD Application (auto-sync, prune, selfHeal)
├── helm/petclinic/               # Helm chart: Chart.yaml, values.yaml, templates/app.yaml
├── k8s/                          # standalone manifests: PostgreSQL + service-binding variant
├── scripts/smoke-test.sh         # release verification + git revert rollback
├── terraform/                    # AWS: VPC, ECR (scan on push, keep 10), Secrets Manager
├── src/                          # Spring PetClinic application (Java 17, Spring Boot, Maven)
├── docs/
│   ├── architecture-compact.png  # compact architecture diagram (shown at the top)
│   ├── architecture-compact.svg  # editable vector source (compact)
│   ├── architecture.png          # detailed architecture diagram
│   ├── architecture.svg          # editable vector source (detailed)
│   └── screenshots/
│       └── grafana-dashboard.png # Grafana dashboard: CPU, memory, error rate, p95 latency
└── README.md
```

---

## Run It Locally

**Prerequisites:** Java 17+ (full JDK), Git, Docker, `kubectl` + a Kubernetes cluster, Helm 3, Argo CD installed in the cluster, Terraform 1.5+ and AWS CLI (only for the IaC section), `bash` + `curl`.

### 1. Run the application

```bash
git clone https://github.com/rehamsamirM/petclinic-devops.git
cd petclinic-devops
./mvnw spring-boot:run
```

Open <http://localhost:8080> · health check: <http://localhost:8080/actuator/health>

### 2. Build and run the container

```bash
docker build -t petclinic:local .
docker run --rm -p 8080:8080 petclinic:local
```

### 3. Deploy to Kubernetes with Helm

The chart expects a PostgreSQL service named `postgres` on port `5432` (database `petclinic`, user `petclinic`) and a Secret `db-secret` with the key `password`, in the same namespace:

```bash
kubectl create secret generic db-secret --from-literal=password='petclinic'

# quick demo database (use a proper Postgres deployment / operator for anything serious)
kubectl run postgres --image=postgres:19.0 --port=5432 \
  --env="POSTGRES_USER=petclinic" --env="POSTGRES_DB=petclinic" --env="POSTGRES_PASSWORD=petclinic"
kubectl expose pod postgres --name=postgres --port=5432

helm upgrade --install petclinic helm/petclinic --namespace default
kubectl rollout status deployment/petclinic
kubectl port-forward service/petclinic 8080:80
```

### 4. Enable GitOps with Argo CD

```bash
kubectl apply -f argocd/app.yaml
kubectl get application petclinic -n argocd
```

From this point on, every push to `main` that passes CI is rolled out automatically — no `kubectl apply` needed.

### 5. Verify a release

```bash
./scripts/smoke-test.sh
```

### 6. Provision the AWS foundation

```bash
cd terraform
terraform init
terraform plan
terraform apply
```

---

## Configuration & Secrets

| Name | Where it lives | Used for |
| --- | --- | --- |
| `SONAR_TOKEN` | GitHub repository secret | SonarCloud analysis and quality gate in the `test` job |
| `GITHUB_TOKEN` | Provided automatically by GitHub Actions | Push the image to GHCR and push the `Deploy <sha>` commit (`packages: write`, `contents: write`) |
| `db-secret` → `password` | Kubernetes Secret in `default` namespace | Injected into `petclinic` as `POSTGRES_PASS` |
| AWS credentials | Local environment / AWS CLI profile | `terraform plan` / `terraform apply` |

No credentials are stored in the repository — that is exactly what the **Gitleaks** job enforces on every run.

---

## Hardening Roadmap

- [ ] Pin GitHub Actions to full commit SHAs instead of version tags (supply-chain hardening)
- [ ] Sync `db-secret` from AWS Secrets Manager with the External Secrets Operator
- [ ] Add HPA, resource requests/limits and a PodDisruptionBudget
- [ ] Centralized logs with Loki + Promtail, and SLO alerting rules in Alertmanager
- [ ] Sign images with Cosign and enforce policies with Kyverno
- [ ] Remote Terraform state (S3 + DynamoDB locking) and separate environments
- [ ] Restrict Actuator endpoints and add Kubernetes NetworkPolicies

---

## Acknowledgements

- Built with ☕ and way too many YAML files by **[Reham Samir](https://github.com/rehamsamirM)** as part of the *DevOps & Cloud training project* (1-week plan by Ezzat Tarek, Sieraj).
- Application: [Spring PetClinic](https://github.com/spring-projects/spring-petclinic) — Apache License 2.0.
- Licensed under [Apache-2.0](LICENSE.txt).

<div align="center">

`#DevOps` `#CICD` `#GitHubActions` `#Gitleaks` `#SonarCloud` `#Docker` `#Trivy` `#GHCR` `#Helm` `#ArgoCD` `#Kubernetes` `#Terraform` `#AWS` `#Prometheus` `#Grafana` `#GitOps`

</div>
