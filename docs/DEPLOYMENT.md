# ResdpMono — Deployment

ResdpMono is a Spring Boot 2.7.x / Java 8 application built with Maven. This
guide covers the prerequisites and system requirements, the local setup with
Docker Compose, how to build and push the image, the AWS EKS deployment with
kubectl, configuration management and the environment variables, security
considerations, and the Java notes for the container.

## Prerequisites and system requirements

| Requirement | Notes |
|---|---|
| AWS CLI | Used for ECR access and for `aws eks update-kubeconfig`. Configured with `aws configure` and IAM permissions for `ecr:*`, `eks:*`, `sts:*` and the kubeconfig write. `aws eks update-kubeconfig` writes `~/.kube/config` — this is the only write the script makes outside the repository. |
| kubectl | Connected to the EKS cluster. Installed from the official Kubernetes release and verified with `kubectl version`. |
| eksctl | Optional helper for creating the cluster (`eksctl create cluster`). Not required to deploy. |
| Docker | Needed to build and push the image (`docker build`, `docker push`). |
| ECR access | The account must be allowed to create/push repositories in the target ECR registry. |
| IAM permissions | The operator needs `ecr:DescribeRepositories`, `ecr:CreateRepository`, `ecr:DescribeImages`, `ecr:GetAuthorizationToken` (via `aws ecr get-login-password`), `eks:DescribeCluster`, `eks:DescribeUpdateKubeconfig`, plus `get`/`list`/`apply`/`delete` on the relevant Kubernetes resources in the namespace. |

The application is packaged as a Spring Boot fat jar and runs on port 8080
(`server.port=8080`). The Kubernetes probes target `/actuator/health` on that
port.

## Local setup with Docker Compose

The project does not include a default database: the application reaches its
external services through environment variables. Create the shell environment
before running compose:

```bash
export DB_URL=jdbc:oracle:thin:@db-prod.resorts-internal.com:1521:ORCL
export DB_USERNAME='<db username>'
export DB_PASSWORD='<db password>'
```

Then:

```bash
docker compose build
docker compose up
```

The compose service is `resdpmono` (image `resdpmono:latest`). It publishes
`8080:8080`, mounts the `report-data` volume at `/app/reports` and the
`backup-data` volume at `/app/backups`, and reads the environment variables
above from the shell that runs compose. If `REPORT_BASE_PATH` or
`BACKUP_PATH` are set in the shell, they are forwarded as well.

## Build and push

The build-push scripts run from the repository root and never change directory.

```bash
scripts/build-push.sh
```

The scripts ask for:

1. A registry choice: `1` for AWS ECR (the target platform) or `2` for Docker Hub.
2. Only the chosen registry's details:
   - AWS ECR — the AWS region, the registry URL (e.g.
     `123456789012.dkr.ecr.us-east-1.amazonaws.com`) and the repository name
     (press Enter to use the sanitized project name, `resdpmono`).
   - Docker Hub — the username, password or access token, and the repository
     path (press Enter to use `<username>/resdpmono`).
3. The image tag (press Enter for `latest`).

The full image name is then built with the sanitized image name and tag, for
example `123456789012.dkr.ecr.us-east-1.amazonaws.com/resdpmono:latest`:

```bash
docker build -f Dockerfile -t <registry>/<repo>:<tag> .
```

The scripts log in and push:

- AWS ECR: `aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $REGISTRY_URL`, then `aws ecr describe-repositories ... || aws ecr create-repository ...`, then `docker push`.
- Docker Hub: `echo $DOCKER_PASSWORD | docker login --username $DOCKER_USERNAME --password-stdin`, then `docker push`.

The Windows variants (`scripts/build-push.bat`, `scripts/deploy-image.bat`)
run the same flow with native Windows commands.

## Deployment to AWS EKS

The deployment is written for AWS EKS. The required pieces are a namespace, a
deployment (two replicas of the application pod), a ClusterIP service, an
internet-facing ALB ingress, and a Kubernetes Secret with the database
credentials.

### Prerequisites: EKS cluster setup and kubectl configuration

1. Provision the EKS cluster (for example with eksctl). A network-annotated
   VPC with public subnets is required by the ALB ingress controller.
2. Install and configure the AWS CLI and kubectl.
3. Update kubeconfig for the cluster:

```bash
aws eks update-kubeconfig --region <aws-region> --name <cluster-name>
```

4. Verify connectivity:

```bash
kubectl cluster-info
```

### Prerequisites: container registry

The image must be pushed to AWS ECR first (see build and push above). The
scripts only need the full image URI, e.g.
`123456789012.dkr.ecr.us-east-1.amazonaws.com/resdpmono:latest`.

### Walkthrough

Run the deploy script from the repository root:

```bash
scripts/deploy-image.sh
```

(or `scripts\deploy-image.bat` on Windows). It asks for:

- the AWS region and the EKS cluster name,
- the target image URI (full path with registry and tag),
- each environment variable the application's configuration needs
  (`DB_URL`, `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT`,
  `APP_NOTIFICATION_ENDPOINT`),
- the database credentials, entered without echo (`read -s` on Linux/macOS).

The script then:

1. Configures kubectl with `aws eks update-kubeconfig --region $AWS_REGION --name $CLUSTER_NAME`.
2. Checks the cluster with `kubectl cluster-info` (exits if unreachable).
3. Replaces every `{{...}}` placeholder in the manifests with sed (pipe-delimited,
   `-i.bak` form, then removes the `.bak` copies).
4. Applies `kubernetes/namespace.yaml`.
5. Creates the `resdpmono-secrets` secret (before the deployment) with the
   database credentials: `kubectl create secret generic resdpmono-secrets --from-literal=DB_USERNAME=... --from-literal=DB_PASSWORD=... --dry-run=client -o yaml | kubectl apply -f -`.
6. Applies the remaining manifests in order: `deployment.yaml`, `service.yaml`, `ingress.yaml`.
7. Waits for the rollout with `kubectl rollout status deployment/resdpmono -n <namespace>`.
8. Shows `kubectl get pods,svc,ingress -n <namespace>` and the application URL
   from the ingress (the ALB DNS name, or the ingress host while the load
   balancer is provisioning).

### Manifests

- `kubernetes/namespace.yaml` — `resdpmono` namespace with label `name: resdpmono`.
- `kubernetes/deployment.yaml` — `resdpmono` deployment, two replicas, selector matchLabels on `app: resdpmono`, one container `resdpmono` with
  `image: "{{IMAGE_URI}}"` on port 8080, environment variables for each external
  dependency (`DB_URL` and the API endpoints as `{{...}}` placeholders,
  credentials from `valueFrom.secretKeyRef`), resource requests (250m / 512Mi) and
  limits (500m / 1Gi), and liveness/readiness probes on `/actuator/health`.
- `kubernetes/service.yaml` — `resdpmono-service` ClusterIP service, port 80 →
  container port 8080, protocol TCP, selector `app: resdpmono`.
- `kubernetes/ingress.yaml` — `resdpmono-ingress`, ALB class annotations
  (`kubernetes.io/ingress.class: alb`, `alb.ingress.kubernetes.io/scheme: internet-facing`),
  host `resdpmono.example.com`, path `/` prefix → `resdpmono-service:80`.

### Troubleshooting

- Pod failures: inspect the pod and logs —
  `kubectl get pods -n resdpmono`, `kubectl describe pod <pod-name> -n resdpmono`,
  `kubectl logs <pod-name> -n resdpmono`. With the datasource indicator
  disabled, the probes should report `/actuator/health` as ready as soon as
  the app starts; a pod that still fails is usually missing
  `DB_URL`/`DB_USERNAME`/`DB_PASSWORD` (the JDBC layer connects at startup).
- Service issues: check the service endpoint and selector —
  `kubectl get svc resdpmono-service -n resdpmono -o yaml`. A mismatch between
  `selector: app: resdpmono` and the pod labels means no endpoints are created;
  confirm the pod has the matching `app: resdpmono` label.
- Ingress problems: check the ingress controller and the ALB status —
  `kubectl describe ingress resdpmono-ingress -n resdpmono`, `kubectl get pods -n resdpmono`.
  If the host is wrong or the ingress class is missing, the ALB will never be created.
  The hostname in the rule is set to `resdpmono.example.com`; point the
  DNS record at the provisioned ALB.

### Scaling and management

- Horizontal scaling: `kubectl scale deployment resdpmono -n resdpmono --replicas=N`
  or an HPA — `kubectl autoscale deployment resdpmono -n resdpmono --min=2 --max=6 --cpu-percent=70`
  (with the metrics server enabled).
- Rolling updates: the deployment uses the default rolling update strategy
  (`maxSurge: 25%`, `maxUnavailable: 25%`). Trigger a new rollout with
  `kubectl set image deployment/resdpmono resdpmono=<registry>/resdpmono:<tag> -n resdpmono`.
- Rollbacks: if a rollout fails, undo it —
  `kubectl rollout undo deployment/resdpmono -n resdpmono` (or
  `kubectl rollout status deployment/resdpmono -n resdpmono` to watch), then
  `kubectl get pods -n resdpmono` to verify the old version is back.
- Deleting a deployment: `kubectl delete deployment resdpmono -n resdpmono`.

## Configuration management and the environment variables

The application reads configuration from environment variables. The Spring Boot
application loads `application.properties` from the jar, which references
`${DB_URL}`, `${DB_USERNAME}` and `${DB_PASSWORD}` — no value is baked into the
image. The Java code reads `REPORT_BASE_PATH` and `BACKUP_PATH` directly.

| Variable | Required | Default (when unset) | Purpose |
|---|---|---|---|
| `DB_URL` | yes | — (no default; the app fails fast) | JDBC URL for the external Oracle database |
| `DB_USERNAME` | yes | — | database username (stored in the secret) |
| `DB_PASSWORD` | yes | — | database password (stored in the secret) |
| `REPORT_BASE_PATH` | no | `/app/reports/` | directory used by the report service |
| `BACKUP_PATH` | no | `/app/backups/` | backup directory (reported by the system info) |
| `APP_PAYMENT_ENDPOINT` | no | — | payment API endpoint (in the manifest; passed to the container) |
| `APP_INVENTORY_ENDPOINT` | no | — | inventory API endpoint (in the manifest; passed to the container) |
| `APP_NOTIFICATION_ENDPOINT` | no | — | notification API endpoint (in the manifest; passed to the container) |
| `JAVA_OPTS` | no | `-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0` | JVM flags at startup |

In Kubernetes, `DB_USERNAME` and `DB_PASSWORD` are injected from the
`resdpmono-secrets` secret. Plain configuration (e.g. `DB_URL`, the API
endpoints) is passed as pod env vars. Do not store credentials in manifests,
ConfigMaps or Dockerfiles.

## Security considerations and best practices

- Secrets never appear in manifests, Dockerfiles, ConfigMaps or comments. All
  credentials (`DB_USERNAME`, `DB_PASSWORD`) live in the Kubernetes Secret and
  reach the container only through `valueFrom.secretKeyRef`.
- The image runs as a non-root user (`spring`) and the JRE never needs root to
  start the application.
- The internet-facing ALB terminates TLS at the load balancer; the pod always
  serves plain HTTP on port 8080 over the internal ClusterIP.
- Credentials must be rotated through the Secret (`kubectl create secret generic
  resdpmono-secrets ... `), not by editing the image or manifests.
- The deployment runs with resource limits; a misconfigured limit will OOM the
  JVM — keep the limit above the heap plus non-heap (as documented in the
  Java notes below).

## Java notes

- The image is a multi-stage build: `maven:3.8.6-openjdk-8-slim` compiles the
  jar, `eclipse-temurin:8-jre` runs it. The application is built to Java 8
  (`java.version=1.8`) and runs on a Java 8 JRE.
- `JAVA_OPTS` defaults to `-Xmx512m -Xms256m -XX:+UseContainerSupport
  -XX:MaxRAMPercentage=75.0`. Because the pod is capped at 1Gi memory,
  `-XX:MaxRAMPercentage=75.0` lets the JVM use up to 75% of the container limit;
  `-Xmx512m` keeps the heap below the limit. Tune these if you raise or lower
  the container limit.
- `SPRING_PROFILES_ACTIVE=prod` is set in the image. There are no profile-specific
  files in the repo today, so the flag is a forward declaration; add
  `application-prod.properties` / `application-dev.properties` alongside
  `spring.datasource.url` / `spring.datasource.username` / `spring.datasource.password`
  overrides per profile as needed.
- `/actuator/health` is the platform's health check. It is exposed via the
  actuator (`management.endpoints.web.exposure.include=health`) and the datasource
  health indicator is disabled (`management.health.db.enabled=false`) so the
  endpoint answers from start-up even if the database is unreachable; liveness
  and readiness probes target this endpoint.
- The application's own work (Spring Boot) runs indefinitely once it starts:
  the container keeps the process running and the probes answer as long as the
  JVM is up. There is no one-shot start-up that ends — the work keeps the
  process alive.

## Related

- Image: `resdpmono:latest` (multi-stage build, `maven:3.8.6-openjdk-8-slim` → `eclipse-temurin:8-jre`).
- Compose service: `resdpmono` (port 8080).
- Kubernetes objects: namespace `resdpmono`, deployment/service/ingress
  `resdpmono`, secret `resdpmono-secrets`.
