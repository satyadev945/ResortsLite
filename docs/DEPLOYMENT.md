# Deployment guide: M-mono-Jv-Mqs (ResortsLite) on AWS EKS

ResortsLite is a Spring Boot 2.7.18 REST application (Java 8, Maven, runnable jar `resortsLite-1.0.0.jar`) that serves resort bookings on port 8080. It uses SQL Server (JDBC) as its database, and the database is reached through environment variables. This guide covers the container, Docker Compose, the build and push scripts, and the Kubernetes deployment on AWS EKS.

## 1. Prerequisites and system requirements

| Tool | Use |
|------|-----|
| Docker 20.10+ | build the image, run Docker Compose |
| AWS CLI v2 | ECR login, `aws eks update-kubeconfig` |
| kubectl (within one minor version of the cluster) | apply the manifests |
| eksctl | create and manage the EKS cluster |
| Java 8 and Maven 3.8+ | only to build outside Docker |

Resources: each pod requests 250m CPU / 512Mi memory and is limited to 500m CPU / 1Gi memory. Keep at least 2 worker nodes with that much headroom (replicas: 2).

IAM permissions: for the user or role that runs the scripts: `ecr:GetAuthorizationToken`, `ecr:CreateRepository`, `ecr:DescribeRepositories`, `ecr:BatchCheckLayerAvailability`, `ecr:InitiateLayerUpload`, `ecr:UploadLayerPart`, `ecr:CompleteLayerUpload`, `ecr:PutImage`, `eks:DescribeCluster`, plus a mapping to a Kubernetes role (aws-auth ConfigMap or EKS access entry) that may create namespaces, secrets, deployments, services and ingresses.

## 2. Local setup with Docker Compose

The compose file has one service, `m-mono-jv-mqs`; the database is not part of it. Point it at your own SQL Server with environment variables set in the shell that runs compose:

```bash
export SPRING_DATASOURCE_URL='jdbc:sqlserver://<host>:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true'
export SPRING_DATASOURCE_USERNAME='<user>'
export DB_PASSWORD='<password>'
docker compose up --build
```

The application listens on http://localhost:8080 and the health endpoint is http://localhost:8080/actuator/health. Volumes: `reports-data` (`/app/reports`), `backups-data` (`/app/backups`), `logs-data` (`/app/logs`).

## 3. Build and push

Run both scripts from the repository root.

- `scripts/build-push.sh` (Linux/macOS) or `scripts\build-push.bat` (Windows).
- They ask for the registry (1. AWS ECR, 2. Docker Hub), then its details (region and account ID for ECR; user name and password for Docker Hub), then `IMAGE_TAG` (empty means `latest`).
- They run `docker build -f Dockerfile -t <registry>/<repo>:<tag> .`, log in (for ECR with `aws ecr get-login-password`), create the ECR repository if it is missing and push the image.

The image URI printed at the end is what `deploy-image` asks for.

## 4. Deployment to AWS EKS

### 4.1 Cluster setup and kubectl configuration

```bash
eksctl create cluster --name <cluster> --region <region> --nodes 2 --node-type t3.medium
aws eks update-kubeconfig --region <region> --name <cluster>
kubectl cluster-info
```

The Ingress needs the AWS Load Balancer Controller installed in the cluster (the Ingress uses `kubernetes.io/ingress.class: alb`). Follow the AWS documentation to install it (IAM OIDC provider, IAM policy, service account, Helm chart `eks/aws-load-balancer-controller`).

### 4.2 Deploy

```bash
./scripts/deploy-image.sh      # Windows: scripts\deploy-image.bat
```

The script asks for the region, the cluster name and the image URI, then for each variable (`SPRING_DATASOURCE_URL`, `SPRING_DATASOURCE_USERNAME`, `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT`, `APP_NOTIFICATION_ENDPOINT`; Enter keeps the value of `application.properties`) and for `DB_PASSWORD` (hidden). It configures kubectl, creates the Secret, fills the `{{...}}` placeholders of `kubernetes/deployment.yaml` (and puts the template back at the end), applies the manifests, waits for `kubectl rollout status deployment/m-mono-jv-mqs -n m-mono-jv-mqs` and shows pods, service and ingress.

### 4.3 The manifests

| File | Content |
|------|---------|
| `kubernetes/namespace.yaml` | Namespace `m-mono-jv-mqs` |
| `kubernetes/configmap.yaml` | `m-mono-jv-mqs-config`: `REPORT_PATH=/app/reports`, `BACKUP_PATH=/app/backups` (the paths the code reads instead of absolute paths) |
| `kubernetes/deployment.yaml` | 2 replicas, container `m-mono-jv-mqs` on port 8080, env placeholders, `DB_PASSWORD` from Secret `m-mono-jv-mqs-secrets`, resources, liveness and readiness probes on `/actuator/health`, `emptyDir` volumes for reports, backups and logs |
| `kubernetes/service.yaml` | `m-mono-jv-mqs-service`, ClusterIP, port 80 to 8080 |
| `kubernetes/ingress.yaml` | `m-mono-jv-mqs-ingress`, ALB internet-facing, host `m-mono-jv-mqs.example.com`, path `/` to the service |

Change the host in `ingress.yaml` to your real domain. Reports written to `emptyDir` volumes are lost when a pod restarts; use a PersistentVolumeClaim (for example EBS CSI or EFS) when they must survive.

## 5. Configuration management and environment variables

| Variable | Purpose | Source |
|----------|---------|--------|
| `DB_PASSWORD` | database password (`spring.datasource.password=${DB_PASSWORD}`) | Secret `m-mono-jv-mqs-secrets`, key `DB_PASSWORD` |
| `SPRING_DATASOURCE_URL` | JDBC URL (Spring relaxed binding of `spring.datasource.url`) | placeholder in deployment.yaml |
| `SPRING_DATASOURCE_USERNAME` | database user | placeholder |
| `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT`, `APP_NOTIFICATION_ENDPOINT` | service endpoints (`app.*.endpoint`) | placeholders |
| `REPORT_PATH` | directory of the reports (default `/app/reports`) | ConfigMap |
| `BACKUP_PATH` | directory of the backups (default `/app/backups`) | ConfigMap |
| `SPRING_PROFILES_ACTIVE`, `JAVA_OPTS` | profile and JVM settings | Dockerfile defaults |

## 6. Security considerations and best practices

- The password is never in the image or in git: the application reads `DB_PASSWORD` from the environment, Kubernetes supplies it from a Secret. Consider AWS Secrets Manager with the Secrets Store CSI driver or External Secrets, and enable EKS envelope encryption of Secrets.
- The container runs as the non-root user `app`; the runtime image installs no extra tools.
- Known vulnerable dependencies are still in `pom.xml` (log4j-core 2.14.1, commons-collections 3.2.1). They were outside this containerization's blockers; upgrade them before going to production.
- The JDBC URL uses `encrypt=false;trustServerCertificate=true`; enable TLS to the database in production.
- Put HTTPS on the ALB (ACM certificate and `alb.ingress.kubernetes.io/certificate-arn`, `listen-ports`).
- The application keeps booking state in the HTTP session and in an in-memory cache; with 2 replicas, session state is per pod. Use ALB sticky sessions or an external session store.
- Use private ECR repositories, image scanning and least-privilege IAM roles.

## 7. Troubleshooting

Pod failures:
- `kubectl get pods -n m-mono-jv-mqs`, `kubectl describe pod <pod> -n m-mono-jv-mqs`, `kubectl logs <pod> -n m-mono-jv-mqs`.
- `ImagePullBackOff`: wrong image URI, or the node role lacks `AmazonEC2ContainerRegistryReadOnly`.
- `CrashLoopBackOff` or failing readiness: the application needs the database at start-up (JPA, `ddl-auto=update`); check `SPRING_DATASOURCE_URL`, the user, the password in the Secret and the network (security groups) to SQL Server. Look for `Communications link failure` or `Login failed` in the logs.
- `OOMKilled`: raise the memory limit and review `JAVA_OPTS`.

Service issues: `kubectl get endpoints -n m-mono-jv-mqs` must list the pod IPs; the selector is `app: m-mono-jv-mqs`; port-forward to test: `kubectl port-forward svc/m-mono-jv-mqs-service 8080:80 -n m-mono-jv-mqs`.

Ingress problems: `kubectl describe ingress m-mono-jv-mqs-ingress -n m-mono-jv-mqs`; check that the AWS Load Balancer Controller runs (`kubectl get pods -n kube-system`), that the subnets carry the `kubernetes.io/role/elb` tag, and the controller logs. The ALB health check path is `/actuator/health`.

EKS access problems: `aws sts get-caller-identity`, and make sure your IAM identity is mapped in the cluster (access entries or aws-auth).

## 8. Scaling and management

- Manual scale: `kubectl scale deployment/m-mono-jv-mqs --replicas=4 -n m-mono-jv-mqs`.
- HPA (needs metrics-server): `kubectl autoscale deployment m-mono-jv-mqs --cpu-percent=70 --min=2 --max=6 -n m-mono-jv-mqs`.
- Rolling update: push a new tag and run the deploy script again, or `kubectl set image deployment/m-mono-jv-mqs m-mono-jv-mqs=<new image> -n m-mono-jv-mqs`; follow with `kubectl rollout status`.
- Rollback: `kubectl rollout undo deployment/m-mono-jv-mqs -n m-mono-jv-mqs`; history with `kubectl rollout history deployment/m-mono-jv-mqs -n m-mono-jv-mqs`.
- Add nodes: `eksctl scale nodegroup --cluster <cluster> --name <nodegroup> --nodes 3`.

## 9. Java notes

JVM settings: the image sets `JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0"`. With the pod limit of 1Gi, the explicit `-Xmx512m` leaves room for metaspace, threads and off-heap memory. When you raise the memory limit, raise `-Xmx` too (or drop `-Xmx`/`-Xms` so `MaxRAMPercentage` rules: 75% of the limit). Override with the `JAVA_OPTS` environment variable. The entrypoint is `sh -c "exec java $JAVA_OPTS ..."`, so java is the first process and receives SIGTERM for a graceful shutdown. The container uses `TZ=UTC` and UTF-8.

Spring profiles: the application has only `application.properties`; `SPRING_PROFILES_ACTIVE` defaults to `default`. Add `application-<profile>.properties` files and set the variable to select one.

Health endpoints: `spring-boot-starter-actuator` was added for the health check; `/actuator/health` (port 8080) is what the liveness and readiness probes and the ALB use. It includes the database check, so a pod is not ready while SQL Server is unreachable. The Docker image has no HEALTHCHECK instruction; the platform probes do that work. Only the `health` actuator endpoint is exposed over HTTP (Spring Boot default).
