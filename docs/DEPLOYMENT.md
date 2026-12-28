# ResortsLite (Test Java mssql db check) - Deployment Guide for AWS EKS

Spring Boot 2.7.18 application on Java 8, built with Maven, packaged as an executable jar and run on `amazoncorretto:8`. It listens on port 8080 and uses a Microsoft SQL Server database that is reached through environment variables (no database is part of this repository).

## 1. Prerequisites and system requirements

- Docker 20.10+ (build and local run) and Docker Compose v2
- AWS CLI v2, configured with `aws configure` or SSO
- kubectl matching the cluster's Kubernetes version (+/- 1 minor)
- eksctl (cluster creation) and the AWS Load Balancer Controller installed in the cluster
- IAM permissions: `ecr:*` on the repository (create, push), `eks:DescribeCluster`, and a cluster access entry or `aws-auth` mapping for your IAM identity
- A reachable SQL Server and its credentials
- Resources per pod: 250m CPU / 512Mi requested, 500m CPU / 1Gi limit; a developer machine needs about 2 GB of free memory to build

## 2. Local setup with Docker Compose

`docker-compose.yml` runs only the application. Provide the settings in the shell that runs compose:

```bash
export SPRING_DATASOURCE_URL='jdbc:sqlserver://<host>:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true'
export DB_USERNAME=<user>
export DB_PASSWORD=<password>
docker compose up --build
```

The application is on http://localhost:8080 and the health endpoint on http://localhost:8080/actuator/health. Reports and backups are kept in the volumes `resortslite-reports` and `resortslite-backups`. Optional: `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT`, `APP_NOTIFICATION_ENDPOINT`, `SPRING_PROFILES_ACTIVE`.

## 3. Build and push

From the repository root:

```bash
./scripts/build-push.sh        # Linux / macOS
scripts\build-push.bat         :: Windows
```

The script asks for the registry (1. AWS ECR, 2. Docker Hub), its details, then IMAGE_TAG (empty means `latest`), builds `docker build -f Dockerfile -t <registry>/<repo>:<tag> .`, logs in and pushes. For ECR it logs in with `aws ecr get-login-password` and creates the repository when it is missing. The final line prints the image URI that `deploy-image` asks for.

## 4. AWS EKS

### Cluster setup and kubectl configuration

```bash
eksctl create cluster --name resortslite-cluster --region us-east-1 --nodes 2 --node-type t3.medium
aws eks update-kubeconfig --region us-east-1 --name resortslite-cluster
kubectl cluster-info
```

Install the AWS Load Balancer Controller (Helm chart `eks/aws-load-balancer-controller`) so that the Ingress annotations `kubernetes.io/ingress.class: alb` and `alb.ingress.kubernetes.io/scheme: internet-facing` create an internet-facing ALB. The cluster's nodes must be able to reach SQL Server (security groups, VPC routing).

### Deploy

```bash
./scripts/deploy-image.sh      # Linux / macOS
scripts\deploy-image.bat       :: Windows
```

The script asks for the region, the cluster name, the image URI, each environment setting (Enter keeps the default from `application.properties`) and the database username and password (the password is not echoed). It then: configures kubectl, checks `kubectl cluster-info`, applies the namespace, creates the Secret `resortslite-secrets` (`DB_USERNAME`, `DB_PASSWORD`), replaces the `{{...}}` placeholders in `kubernetes/deployment.yaml` with sed (the script edits the file in place; restore the placeholders from version control before the next run), applies the deployment, service and ingress, waits with `kubectl rollout status deployment/resortslite -n resortslite` and shows `kubectl get pods,svc,ingress -n resortslite`.

### The manifests

| File | Content |
|---|---|
| `kubernetes/namespace.yaml` | Namespace `resortslite`, label `name: resortslite` |
| `kubernetes/deployment.yaml` | 2 replicas, container `resortslite`, image `{{IMAGE_URI}}`, port 8080, environment placeholders for the datasource URL and the three service endpoints, `DB_USERNAME`/`DB_PASSWORD` from the Secret `resortslite-secrets`, `REPORT_PATH=/app/reports` and `BACKUP_PATH=/app/backups` on `emptyDir` volumes (fsGroup 1000), requests 250m/512Mi, limits 500m/1Gi, liveness probe `/actuator/health/liveness` (60 s delay) and readiness probe `/actuator/health/readiness` (30 s delay) |
| `kubernetes/service.yaml` | `resortslite-service`, ClusterIP, port 80 to 8080 |
| `kubernetes/ingress.yaml` | `resortslite-ingress`, ALB annotations, host `resortslite.example.com`, path `/` to the service on port 80 |

Reports on an `emptyDir` do not survive a pod restart; mount a PersistentVolumeClaim (EBS/EFS) at `/app/reports` if they must be kept.

## 5. Configuration management and environment variables

| Variable | Purpose | Where it comes from |
|---|---|---|
| `DB_USERNAME`, `DB_PASSWORD` | referenced by `spring.datasource.username` / `password` | Kubernetes Secret `resortslite-secrets` |
| `SPRING_DATASOURCE_URL` | JDBC URL of SQL Server (overrides `spring.datasource.url`) | deployment placeholder |
| `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT`, `APP_NOTIFICATION_ENDPOINT` | `app.*.endpoint` properties | deployment placeholders |
| `REPORT_PATH` (default `/app/reports`) | report directory used by `ReportService` and `BookingController` | deployment env |
| `BACKUP_PATH` (default `/app/backups`) | backup directory | deployment env |
| `SPRING_PROFILES_ACTIVE` | Spring profile | deployment placeholder |
| `JAVA_OPTS` | JVM options | Dockerfile default |

## 6. Security considerations and best practices

- Credentials are only in the Secret; none is in the image or the repository. Consider AWS Secrets Manager with the Secrets Store CSI driver, and rotate the database password that was previously committed to the source.
- The container runs as the non-root user 1000.
- `log4j-core` 2.14.1 (Log4Shell) and `commons-collections` 3.2.1 are still declared in `pom.xml`; they were not part of this containerization and should be upgraded.
- Terminate TLS on the ALB (add an ACM certificate annotation) and enable `encrypt=true` for SQL Server when the server supports it.
- Use private ECR repositories with image scanning, and restrict the node IAM role.

## 7. Troubleshooting

- **Pod failures**: `kubectl get pods -n resortslite`, `kubectl describe pod <pod> -n resortslite`, `kubectl logs <pod> -n resortslite`. `CrashLoopBackOff` at start usually means SQL Server is unreachable or `DB_USERNAME`/`DB_PASSWORD` are wrong (Hibernate connects at start-up). `ImagePullBackOff`: wrong image URI or the node role lacks ECR read access. `OOMKilled`: raise the memory limit and lower `-Xmx`.
- **Service issues**: `kubectl get endpoints -n resortslite`; empty endpoints mean the readiness probe fails. Test with `kubectl port-forward svc/resortslite-service 8080:80 -n resortslite`.
- **Ingress problems**: `kubectl describe ingress resortslite-ingress -n resortslite`; check that the AWS Load Balancer Controller is running (`kubectl get pods -n kube-system`), that subnets are tagged for ALBs, and that DNS for `resortslite.example.com` points to the ALB. The ALB health check uses `/actuator/health/readiness`.
- **Rollback**: `kubectl rollout undo deployment/resortslite -n resortslite`.

## 8. Scaling and management

```bash
kubectl scale deployment/resortslite --replicas=4 -n resortslite
kubectl autoscale deployment resortslite --cpu-percent=70 --min=2 --max=6 -n resortslite   # HPA, needs metrics-server
kubectl set image deployment/resortslite resortslite=<new-image-uri> -n resortslite        # rolling update
kubectl rollout status deployment/resortslite -n resortslite
kubectl rollout history deployment/resortslite -n resortslite
kubectl rollout undo deployment/resortslite -n resortslite                                  # rollback
```

Scale the node group with `eksctl scale nodegroup`. Session state (`HttpSession`) and the booking cache are held in each pod's memory, so use sticky sessions on the ALB or externalize them before relying on several replicas.

## 9. Java notes

- **JVM settings**: `JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8 -Duser.timezone=UTC"`. With the 1Gi limit, `-Xmx512m` leaves room for metaspace, threads and native memory. If you raise the limit, raise `-Xmx` (or remove it so that `MaxRAMPercentage` decides). Override with the `JAVA_OPTS` environment variable. `ENTRYPOINT` uses `exec java`, so Java is PID 1 and handles SIGTERM for a graceful shutdown. `TZ=UTC`, `LANG=C.UTF-8`.
- **Spring profiles**: set `SPRING_PROFILES_ACTIVE` (default `default`); the project has only `application.properties`.
- **Health endpoints**: `spring-boot-starter-actuator` was added. `management.endpoints.web.exposure.include=health` exposes only `/actuator/health`, and `management.endpoint.health.probes.enabled=true` adds `/actuator/health/liveness` (Kubernetes liveness probe) and `/actuator/health/readiness` (readiness probe and ALB health check). They run on the application port 8080. The Dockerfile has no HEALTHCHECK; the platform probes the endpoints.
