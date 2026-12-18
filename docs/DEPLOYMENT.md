# ResortsLite — Deployment Guide (AWS EKS)

This document describes how to build, containerize and deploy **ResortsLite** (Java 8 / Spring Boot 2.7.18) onto **AWS EKS**, and how to run it locally with Docker Compose.

---

## Table of Contents

- [Prerequisites and System Requirements](#prerequisites-and-system-requirements)
- [Configuration Management and Environment Variables](#configuration-management-and-environment-variables)
- [Local Setup with Docker Compose](#local-setup-with-docker-compose)
- [Building and Pushing the Image](#building-and-pushing-the-image)
- [Deploying to AWS EKS](#deploying-to-aws-eks)
  - [EKS Cluster Setup and kubectl Configuration](#eks-cluster-setup-and-kubectl-configuration)
  - [Manifest-by-Manifest Walkthrough](#manifest-by-manifest-walkthrough)
  - [Troubleshooting](#troubleshooting)
  - [Scaling and Management](#scaling-and-management)
- [Security Considerations and Best Practices](#security-considerations-and-best-practices)
- [Java Notes](#java-notes)

---

## Prerequisites and System Requirements

| Tool | Notes |
|---|---|
| Java 8 (JDK 8) | Target platform here is Java 8; the project's `java.version` is pinned at 1.8. The build stage uses the project's own toolchain (Maven image with JDK 8). |
| Maven 3.8.x | Only needed for local builds. The container build is self-contained (`maven:3.8.6-openjdk-8-slim`). |
| Docker | Required for the build, the image and `docker compose`. |
| Docker Compose | For local development (`docker compose up`). |
| AWS CLI | Must be configured (`aws configure` or `AWS_PROFILE`) with permissions to: `ecr:*` for the target repository, `sts:GetCallerIdentity`, `eks:DescribeCluster`, `eks:UpdateKubeconfig` and the IAM identity used to deploy to the EKS cluster. |
| kubectl | Must be installed and able to reach the cluster (used by `scripts/deploy-image.sh`). |
| eksctl | Recommended for cluster provisioning and verification (EKS managed via Kubernetes, not AWS services directly). |
| AWS EKS cluster | A Kubernetes cluster version 1.27+ created with eksctl or the AWS console. The cluster name and region are prompted at deploy time. |

The default EKS credentials helpers are:

```bash
aws configure            # set a profile with ECR/EKS permissions
export AWS_PROFILE=<profile>
aws sts get-caller-identity   # verify identity
```

---

## Configuration Management and Environment Variables

The application reads its configuration from `src/main/resources/application.properties` and from environment variables. In the container, configuration is injected through environment variables (12-factor), never by editing the jar.

| Variable | Source | Required? | Purpose |
|---|---|---|---|
| `DB_PASSWORD` | inherited from the environment / Kubernetes Secret | **Required** (runtime) | Oracle datasource password, referenced as `${DB_PASSWORD}` in `application.properties`. Never written as a literal. |
| `SPRING_DATASOURCE_URL` | env (falls back to the properties file) | Recommended | Oracle JDBC URL. The properties file carries the current value; deployments should provide a real one. |
| `APP_PAYMENT_ENDPOINT` / `APP_INVENTORY_ENDPOINT` / `APP_NOTIFICATION_ENDPOINT` | env (falls back to the properties file) | Recommended | Internal service endpoints named in the configuration. |
| `REPORTS_PATH` | env (`System.getenv("REPORTS_PATH")`) | Optional | Directory the report generator writes into. Defaults to `/app/reports`. |
| `BACKUP_PATH` | env (`System.getenv("BACKUP_PATH")`) | Optional | Directory reported as the backup target. Defaults to `/app/backups`. |

In Kubernetes, `DB_PASSWORD` is stored in the Secret named `resortslite-secrets` (created by `scripts/deploy-image.sh` before the deployment is applied) and referenced via `valueFrom.secretKeyRef`. All other environment variables are rendered in the Deployment by the deploy script and stored in plain `Deployment.spec.template.spec.containers[*].env` entries.

Non-secret configuration (application defaults in `application.properties`) is baked into the image; secrets and per-environment endpoints are injected at runtime.

---

## Local Setup with Docker Compose

1. Export a database password for the local environment:

   ```bash
   export DB_PASSWORD='<your-local-password>'
   ```

2. (Optional) Export overrides for the internal service endpoints; they fall back to the application defaults:

   ```bash
   export SPRING_DATASOURCE_URL='jdbc:oracle:thin:@db-prod.resorts-internal.com:1521:ORCL'
   ```

3. Start the application:

   ```bash
   docker compose up --build
   ```

The application listens on `http://localhost:8080` (as configured in `application.properties`). The health endpoint answers on the same port at `/actuator/health`.

The named volumes `reports-data` and `backups-data` persist the report and backup directory contents (`/app/reports` and `/app/backups` inside the container).

---

## Building and Pushing the Image

The image is built from the multi-stage `Dockerfile` in the repository root:

- **Build stage** — `maven:3.8.6-openjdk-8-slim` (Java 8, as required by the project): `mvn -B dependency:go-offline` then `mvn -B clean package -DskipTests`, producing the Spring Boot runnable jar.
- **Runtime stage** — `eclipse-temurin:8-jre`, non-root user (`app`), `EXPOSE 8080`, JVM flags via `JAVA_OPTS`.

Run the helper script (never `mvn` directly for production):

```bash
# Linux / macOS
./scripts/build-push.sh

# Windows (PowerShell / CMD)
scripts\build-push.bat
```

The script prompts for the registry (AWS ECR or Docker Hub), the registry details (AWS region + repository for ECR; username + access token + repository for Docker Hub), and the image tag, then builds (`docker build -f Dockerfile -t <registry>/<repository>:<tag> .`) and pushes.

- **AWS ECR (target platform)** needs the AWS CLI and docker. The script logs in with `aws ecr get-login-password --region <region> | docker login --username AWS --password-stdin <registry>` and creates the repository if it does not exist (`aws ecr create-repository ...`).
- **Docker Hub** needs docker only. The token is read without echoing it where the shell allows.

After the push, deploy with `./scripts/deploy-image.sh` (or `scripts\deploy-image.bat` on Windows).

---

## Deploying to AWS EKS

### EKS Cluster Setup and kubectl Configuration

1. Create an EKS cluster (for example with eksctl):

   ```bash
   eksctl create cluster --name <your-cluster> --region <your-region> --nodegroup-name ng --nodes 2
   ```

2. Configure kubectl (the deploy script does this automatically):

   ```bash
   aws eks update-kubeconfig --region <your-region> --name <your-cluster>
   kubectl cluster-info
   ```

3. Deploy the pushed image:

   ```bash
   ./scripts/deploy-image.sh
   # or on Windows
   scripts\deploy-image.bat
   ```

   The script asks for:
   - the AWS region (default `us-east-1`) and the EKS cluster name,
   - the full image URI (registry, repository and tag),
   - each environment variable the application's configuration names (`SPRING_DATASOURCE_URL`, `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT`, `APP_NOTIFICATION_ENDPOINT`) — press Enter to keep the current `application.properties` value,
   - the `DB_PASSWORD` credential (read without echoing it).

   It then configures kubectl, replaces the `{{IMAGE_URI}}` / `{{NAMESPACE}}` / variable placeholders in the manifests, applies the manifests and waits for the rollout.

### Manifest-by-Manifest Walkthrough

| Manifest | Role |
|---|---|
| `kubernetes/namespace.yaml` | Namespace named `resortslite` with the label `name: resortslite`. |
| `kubernetes/deployment.yaml` | Deployment `resortslite` in the `resortslite` namespace: 2 replicas, selector `app: resortslite`, container `resortslite` (image `{{IMAGE_URI}}`), container port 8080, env (external dependencies with `{{NAME}}` placeholders + `DB_PASSWORD` from the secret), resource requests/limits (250m/512Mi → 500m/1Gi), liveness/readiness probes on `GET /actuator/health` (port 8080). |
| `kubernetes/service.yaml` | `ClusterIP` Service `resortslite-service` (port 80 → 8080) with selector `app: resortslite`. |
| `kubernetes/ingress.yaml` | `Ingress` `resortslite-ingress` for the host `resortslite.example.com` (path `/` → `resortslite-service:80`) with the AWS Load Balancer Controller annotations (`kubernetes.io/ingress.class: alb`, `alb.ingress.kubernetes.io/scheme: internet-facing`). |

### Secrets

`scripts/deploy-image.sh` creates the `resortslite-secrets` Kubernetes Secret after the Namespace and before the Deployment:

```bash
kubectl create secret generic resortslite-secrets -n resortslite \
  --from-literal=DB_PASSWORD=<value> --dry-run=client -o yaml | kubectl apply -f -
```

One key per credential; the Deployment references it via `valueFrom.secretKeyRef` (name `resortslite-secrets`, key `DB_PASSWORD`).

### Troubleshooting

| Symptom | Check |
|---|---|
| Pods never become ready | `kubectl get pods -n resortslite`. If they crash-loop, check `kubectl logs <pod> -n resortslite` (e.g. the database endpoint, `/app/reports` write access). |
| Readiness probe keeps failing | `kubectl describe deployment resortslite -n resortslite`. The health check hits `GET /actuator/health` on port 8080; the endpoint answers from start-up, but the Oracle datasource is intentionally excluded from the health indicator so the probe reflects the application, not the database. |
| Endpoints are unreachable | Service selector (`app: resortslite`) must match the pod labels; ingress must point at `resortslite-service` port 80. |
| Ingress never gets an ALB | The AWS Load Balancer Controller must be installed for the cluster; verify `kubectl get ingressclass` and the controller logs (`kubectl logs -n kube-system -l app.kubernetes.io/name=aws-load-balancer-controller`). The ALB is created asynchronously — wait for `ingress.status.loadBalancer.ingress[].hostname` to appear. |
| Pods not scheduled | Check node resources (`kubectl top nodes`), taints/tolerations and the Deployment's resource limits. |
| `kubectl rollout status` times out | The deployment did not become ready; `scripts/deploy-image.sh` prints rollback instructions — undo with `kubectl rollout undo deployment/resortslite -n resortslite` and verify with `kubectl rollout status deployment/resortslite -n resortslite`. |

### Scaling and Management

- **Replicas**: edit `spec.replicas` in `kubernetes/deployment.yaml` (default 2).
- **Horizontal Pod Autoscaler**: `kubectl autoscale deployment resortslite -n resortslite --min=2 --max=6 --cpu-percent=70` (requires metrics-server).
- **Rolling updates** — replace the image in the Deployment:

  ```bash
  kubectl set image deployment/resortslite resortslite=<registry>/<repository>:<new-tag> -n resortslite
  kubectl rollout status deployment/resortslite -n resortslite
  ```

- **Rollback**: `kubectl rollout undo deployment/resortslite -n resortslite`; history with `kubectl rollout history deployment/resortslite -n resortslite`.
- **Deleting**: `kubectl delete -f kubernetes/` (after removing the ingress and Secret; the Namespace can be deleted with `kubectl delete namespace resortslite`).

---

## Security Considerations and Best Practices

- **Credentials**: `DB_PASSWORD` is never written in tracked files, in the image or in comments. It is read from the environment and injected as a Kubernetes Secret. The source code and properties files contain no literal credentials.
- **Network**: the ALB is configured `internet-facing` with HTTP traffic; TLS termination and host certificates should be added at the ALB / ingress level before a public launch (e.g. ACM certificates with the AWS Load Balancer Controller).
- **Least privilege**: the deployment runs on a non-root user (`app`, UID reserved by the image) with read-only application state, no write access beyond `/app/reports` and `/app/backups`.
- **Provenance**: build from the repository at an audited commit; keep `Dockerfile`, `pom.xml` and `application.properties` under change control. Run the build offline afterwards (the image is built in a sandbox) and avoid mounting the repository into the container.
- **Secrets in the Kubernetes cluster**: Secrets are stored in the control plane unencrypted by default — prefer AWS Secrets Manager / External Secrets Operator for production. Keep resource tags/labels consistent (`name: resortslite`) so governance tooling can find the resource set.
- **Resource limits**: requests and limits are set (250m/512Mi requests, 500m/1Gi limits); keep the JVM flags (`-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0`) aligned with the 1Gi limit.
- **Health checks**: the probes hit `/actuator/health`; the endpoint is implemented with the Spring Boot Actuator starter and answers from start-up. Do not disable the health indicator — the platform depends on it.

---

## Java Notes

- **JVM settings**: the image sets `JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0"` via an `ENTRYPOINT` in JSON notation that uses `sh -c "exec java $JAVA_OPTS ..."`, so `java` — not the shell — is the first process and receives the platform's SIGTERM (graceful shutdown). The `-Xms256m` reserves a starting heap, the `-Xmx512m` caps it at half the 1Gi limit, `-XX:+UseContainerSupport` reads limits from cgroups (Java 8u191+) and `-XX:MaxRAMPercentage=75.0` uses up to 75% of the cgroup limit. The entrypoint reads `JAVA_OPTS` from the environment so operators can override it.
- **Spring profiles**: `SPRING_PROFILES_ACTIVE=prod` is set in the image (no `application-prod.properties` exists today; add one when it is needed). Logging defaults to `LOGGING_LEVEL_ROOT=INFO`.
- **Health endpoint**: `/actuator/health` (Spring Boot Actuator). The database health indicator is disabled (`management.health.db.enabled=false`) so that the endpoint answers from start-up even when the Oracle datasource is unreachable; the platform probes (`livenessProbe` / `readinessProbe`) rely on the process being up, not on the external database.
- **Packaging**: the Spring Boot Maven plugin repackages the jar into a runnable Spring Boot fat jar (`java -jar`). There are no H2/Oracle assumptions in the image beyond the `application.properties` defaults.
