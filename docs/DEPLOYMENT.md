# ResortsLite deployment guide (Docker and AWS EKS)

ResortsLite is a Spring Boot 2.7.18 REST application (booking and report endpoints) built with Maven on Java 8. It listens on port 8080, reaches a SQL Server database and three internal HTTP services through environment variables, and writes report files under `REPORT_PATH`.

## 1. Prerequisites and system requirements

- Docker 20.10 or newer (to build the image and to run Docker Compose).
- AWS CLI v2, configured with `aws configure` or SSO.
- kubectl matching the cluster version (one minor version apart at most).
- eksctl (to create the cluster, optional if you already have one).
- IAM permissions: `ecr:*` for the repository used (create, push), `eks:DescribeCluster` for `aws eks update-kubeconfig`, and a Kubernetes RBAC role that can create namespaces, deployments, services, ingresses and secrets in the cluster.
- AWS Load Balancer Controller installed in the cluster (the ingress uses the `alb` class).
- A reachable SQL Server database and the internal payment, inventory and notification services.
- Resources: 2 pods, each requesting 250m CPU and 512Mi memory (limits 500m and 1Gi).

## 2. Local setup with Docker Compose

`docker-compose.yml` runs only the application. The database and the other services are external and reached through variables, which Compose reads from the shell. Credentials are never written in the file.

```bash
export SPRING_DATASOURCE_URL='jdbc:sqlserver://<host>:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true'
export SPRING_DATASOURCE_USERNAME='<user>'
export DB_PASSWORD='<password>'
export APP_PAYMENT_ENDPOINT='http://<payment-host>:9090/charge'
export APP_INVENTORY_ENDPOINT='http://<inventory-host>:8081/rooms'
export APP_NOTIFICATION_ENDPOINT='http://<notify-host>:7070/send'
docker compose up --build
```

The application is then on http://localhost:8080 and its health on http://localhost:8080/actuator/health. Reports and backups go to the named volumes `resortslite-reports` and `resortslite-backups`.

## 3. Build and push the image

Run from the repository root:

- Linux and macOS: `./scripts/build-push.sh`
- Windows: `scripts\build-push.bat`

The script asks for the registry (1. AWS ECR, 2. Docker Hub), then the details of the chosen one, then `IMAGE_TAG` (empty means `latest`). It builds with `docker build -f Dockerfile -t <registry>/<repo>:<tag> .`, logs in (for ECR with `aws ecr get-login-password`, creating the repository when it is missing) and pushes. Note the full image URI it prints: `deploy-image` asks for it.

## 4. Deployment to AWS EKS

### 4.1 Cluster setup and kubectl configuration

```bash
eksctl create cluster --name resortslite-cluster --region us-east-1 --nodes 2 --node-type t3.medium
aws eks update-kubeconfig --region us-east-1 --name resortslite-cluster
kubectl cluster-info
```

Install the AWS Load Balancer Controller (Helm chart `eks/aws-load-balancer-controller`) following the AWS documentation, so the ingress gets an ALB.

### 4.2 Deploy with the script

- Linux and macOS: `./scripts/deploy-image.sh`
- Windows: `scripts\deploy-image.bat`

The script asks for the AWS region, the cluster name, the image URI, one value for each environment variable (press Enter to skip) and the database password (hidden in the .sh; shown while typed in the .bat). It then configures kubectl, checks `kubectl cluster-info`, fills the `{{...}}` placeholders of `kubernetes/deployment.yaml` (the file is restored to its template afterwards), applies the namespace, creates the Secret `resortslite-secrets`, applies the deployment, service and ingress in that order, waits for `kubectl rollout status deployment/resortslite -n resortslite` and shows `kubectl get pods,svc,ingress -n resortslite` with the ingress address.

### 4.3 The manifests

| File | What it holds |
| --- | --- |
| `kubernetes/namespace.yaml` | Namespace `resortslite`, label `name: resortslite`. |
| `kubernetes/deployment.yaml` | Deployment `resortslite`, 2 replicas, container port 8080, image `"{{IMAGE_URI}}"`, environment (datasource URL and user, the three endpoints, report and backup paths), `DB_PASSWORD` from the Secret `resortslite-secrets`, resources, liveness and readiness probes on the actuator, `emptyDir` volumes for `/app/reports` and `/app/backups`. |
| `kubernetes/service.yaml` | Service `resortslite-service`, ClusterIP, port 80 to 8080. |
| `kubernetes/ingress.yaml` | Ingress `resortslite-ingress` with the AWS Load Balancer Controller annotations (`kubernetes.io/ingress.class: alb`, `alb.ingress.kubernetes.io/scheme: internet-facing`), host `resortslite.example.com`, path `/` to the service on port 80. |

Replace `resortslite.example.com` with your own host and point its DNS record at the ALB address.

### 4.4 Rollback

```bash
kubectl rollout undo deployment/resortslite -n resortslite
kubectl rollout history deployment/resortslite -n resortslite
```

### 4.5 Troubleshooting

- Pods in `CrashLoopBackOff` or not ready: `kubectl describe pod <pod> -n resortslite` and `kubectl logs <pod> -n resortslite`. The application fails to start when it cannot reach the database or when `DB_PASSWORD` is missing (`Could not resolve placeholder 'DB_PASSWORD'`). Check the Secret: `kubectl get secret resortslite-secrets -n resortslite`.
- `ImagePullBackOff`: the node role needs `AmazonEC2ContainerRegistryReadOnly`, and the image URI must exist in ECR in the same account and region.
- Service problems: `kubectl get endpoints resortslite-service -n resortslite` must list pod addresses; if empty, the pods are not ready or the selector `app: resortslite` does not match.
- Ingress problems: `kubectl describe ingress resortslite-ingress -n resortslite`; no ADDRESS means the AWS Load Balancer Controller is missing or lacks IAM permissions (`kubectl logs -n kube-system deployment/aws-load-balancer-controller`). The ALB target group health check uses `/actuator/health/readiness`.
- Database unreachable from the pods: check the security group of the database allows the node or pod security group on port 1433.

### 4.6 Scaling and management

- Manual: `kubectl scale deployment/resortslite --replicas=4 -n resortslite`.
- HPA (needs metrics-server): `kubectl autoscale deployment resortslite -n resortslite --cpu-percent=70 --min=2 --max=6`.
- Rolling updates: push a new tag and run `kubectl set image deployment/resortslite resortslite=<new image URI> -n resortslite`, then `kubectl rollout status`.
- Cluster nodes: `eksctl scale nodegroup --cluster resortslite-cluster --name <nodegroup> --nodes 3`.

## 5. Configuration and environment variables

| Variable | Purpose | Where it comes from |
| --- | --- | --- |
| `SPRING_DATASOURCE_URL` | JDBC URL of the SQL Server database (Spring relaxed binding of `spring.datasource.url`). | `{{...}}` placeholder filled by the script |
| `SPRING_DATASOURCE_USERNAME` | Database user. | placeholder |
| `DB_PASSWORD` | Database password, read by `spring.datasource.password=${DB_PASSWORD}`. | Secret `resortslite-secrets`, key `DB_PASSWORD` |
| `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT`, `APP_NOTIFICATION_ENDPOINT` | Internal service endpoints (`app.*.endpoint`). | placeholders |
| `REPORT_PATH` | Directory for generated reports (default `/app/reports`). | Deployment env, `emptyDir` mount |
| `BACKUP_PATH` | Backup directory (default `/app/backups`). | Deployment env, `emptyDir` mount |
| `SPRING_PROFILES_ACTIVE` | Spring profile (`prod`). | Dockerfile and Deployment |
| `JAVA_OPTS` | JVM options. | Dockerfile |

`emptyDir` volumes are lost when a pod restarts. Use a PersistentVolumeClaim (EBS or EFS) or object storage if the reports must be kept.

## 6. Security considerations and best practices

- The database password is no longer in `application.properties`; it comes from the environment. The password that used to be committed was exposed in the repository history: rotate it.
- Create the Secret with the script or `kubectl create secret generic`; for production prefer AWS Secrets Manager with the Secrets Store CSI driver. Never put credentials in a ConfigMap or in the image.
- The container runs as the non-root user `app`.
- The JDBC URL uses `encrypt=false;trustServerCertificate=true`, and the internal service endpoints use plain HTTP: enable TLS before going to production.
- The pom still depends on log4j-core 2.14.1 (Log4Shell) and commons-collections 3.2.1; they were not in scope of this containerization and should be upgraded.
- The ingress is internet-facing over HTTP: add an ACM certificate (`alb.ingress.kubernetes.io/certificate-arn`) and `listen-ports` for HTTPS.
- HTTP sessions and the booking cache are kept in each pod's memory, so with 2 replicas the session data of one pod is not visible to the other (not changed here).
- Only the `health` actuator endpoint is exposed.

## 7. Java notes

- JVM settings (`JAVA_OPTS` in the Dockerfile): `-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0`. With the pod limit of 1Gi, the 512m heap leaves room for metaspace, threads and buffers; the explicit `-Xmx` takes precedence over `MaxRAMPercentage`. If you raise the memory limit, raise `-Xmx` or remove it so the 75% rule applies. Override at run time with the `JAVA_OPTS` environment variable. `UseContainerSupport` needs Java 8u191 or newer, which the `eclipse-temurin:8-jre` image provides.
- The container starts with `exec java $JAVA_OPTS -jar /app/app.jar`, so java receives SIGTERM and Spring shuts down gracefully.
- Spring profiles: `SPRING_PROFILES_ACTIVE=prod` is set; the project has no profile specific files, so the single `application.properties` applies. Add `application-prod.properties` to change behaviour per profile.
- Health endpoints (added with `spring-boot-starter-actuator`): `/actuator/health` (overall, includes the database), `/actuator/health/liveness` and `/actuator/health/readiness` (probes enabled by `management.endpoint.health.probes.enabled=true`). Kubernetes probes use the last two, on port 8080, so a database outage does not restart the pods. The Dockerfile has no HEALTHCHECK; the platform probes the application.
- Start-up: the application needs about 30 to 60 seconds, hence the probe delays (readiness 30s, liveness 60s). Increase them if the database is slow.
