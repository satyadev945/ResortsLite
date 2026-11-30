# Deployment Guide: Mono-Jav-Mqqsl-db-3 (ResortsLite) on AWS EKS

Spring Boot 2.7.18 application (Java 8, Maven, executable jar) that listens on port **8080**.
Image name and Kubernetes objects: `mono-jav-mqqsl-db-3`.

## 1. Prerequisites and system requirements

- Docker (to build the image), the AWS CLI v2, `kubectl`, `eksctl` (to create a cluster).
- An AWS account with IAM permissions for ECR (`ecr:*` on the repository, `ecr:GetAuthorizationToken`), EKS (`eks:DescribeCluster`, `eks:ListClusters`) and, for cluster creation, EC2, IAM, CloudFormation and VPC.
- The AWS Load Balancer Controller installed in the cluster (the ingress uses the `alb` class).
- External services reached through environment variables (they are not part of this project): a SQL Server database (`SPRING_DATASOURCE_URL`, `DB_USERNAME`, `DB_PASSWORD`) and a Redis server such as Amazon ElastiCache (`REDIS_HOST`, `REDIS_PORT`, `REDIS_PASSWORD`, `REDIS_SSL`). The application needs the Redis server for its HTTP sessions and its booking cache.
- Build machine: 2 CPU and 4 GB RAM or more. Pod: requests 250m CPU / 512Mi, limits 500m CPU / 1Gi.

## 2. Local setup with Docker Compose

`docker-compose.yml` has one service, the application. The database and Redis are not started by it: point it to your own with environment variables. Credentials are taken from the shell, never written in the file.

```bash
export SPRING_DATASOURCE_URL='jdbc:sqlserver://<host>:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true'
export DB_PASSWORD='...'
export REDIS_HOST='<redis host>'
docker compose up --build
```

Then open http://localhost:8080/actuator/health. Reports and backups are written to the volumes `reports-data` and `backups-data`.

## 3. Build and push the image

From the repository root:

- Linux and macOS: `./scripts/build-push.sh`
- Windows: `scripts\build-push.bat`

The script asks for the registry (1. AWS ECR, 2. Docker Hub), its details and IMAGE_TAG (empty means `latest`), builds with `docker build -f Dockerfile -t <registry>/<repo>:<tag> .`, logs in and pushes. For ECR it logs in with `aws ecr get-login-password` and creates the repository when it is missing.

## 4. Deploy to AWS EKS

### 4.1 Cluster setup and kubectl configuration

```bash
eksctl create cluster --name my-cluster --region us-east-1 --nodes 2
aws eks update-kubeconfig --region us-east-1 --name my-cluster
kubectl cluster-info
```

Install the AWS Load Balancer Controller (IAM OIDC provider, IAM policy, service account, Helm chart `eks/aws-load-balancer-controller`). The security groups of ElastiCache and of the database must allow the pods of the cluster.

### 4.2 Deploy with the script

`./scripts/deploy-image.sh` (or `scripts\deploy-image.bat`) asks for the region, the cluster name, the image URI (registry, repository and tag) and for each environment variable, then it:

1. configures kubectl (`aws eks update-kubeconfig`) and checks it (`kubectl cluster-info`);
2. applies `kubernetes/namespace.yaml`;
3. creates the Secret `mono-jav-mqqsl-db-3-secrets` (`DB_PASSWORD`, `REDIS_PASSWORD`) from the values you type (not echoed);
4. replaces the `"{{...}}"` placeholders of `deployment.yaml` (the template file is restored afterwards) and applies deployment, service and ingress in that order;
5. waits for `kubectl rollout status deployment/mono-jav-mqqsl-db-3 -n mono-jav-mqqsl-db-3` and shows pods, service, ingress and the URL.

### 4.3 The manifests

| File | Content |
|---|---|
| `kubernetes/namespace.yaml` | Namespace `mono-jav-mqqsl-db-3` with the label `name`. |
| `kubernetes/deployment.yaml` | 2 replicas, container `mono-jav-mqqsl-db-3` on port 8080, environment variables (placeholders for the database URL, the user, Redis and the payment API; the credentials come from the Secret), requests and limits, liveness probe `/actuator/health/liveness`, readiness probe `/actuator/health/readiness`, `emptyDir` volumes for `/app/reports` and `/app/backups`, runs as user 1000. |
| `kubernetes/service.yaml` | `mono-jav-mqqsl-db-3-service`, ClusterIP, port 80 to 8080. |
| `kubernetes/ingress.yaml` | `mono-jav-mqqsl-db-3-ingress`, class `alb`, `internet-facing`, host `mono-jav-mqqsl-db-3.example.com`, path `/` to the service. Change the host to your own domain. |

## 5. Configuration management and environment variables

| Variable | Use |
|---|---|
| `APP_PORT` | HTTP port (default 8080); also `SERVER_PORT` of the report info. |
| `SPRING_DATASOURCE_URL` | JDBC URL of the SQL Server database. |
| `DB_USERNAME` / `DB_PASSWORD` | Database user (default `admin`) and password (Secret). |
| `REDIS_HOST`, `REDIS_PORT`, `REDIS_SSL`, `REDIS_PASSWORD` | Redis for sessions and cache (password in the Secret; set `REDIS_SSL=true` for ElastiCache with in-transit encryption). |
| `PAYMENT_API_URL` | Payment service endpoint. |
| `REPORT_PATH`, `BACKUP_PATH` | Directories for reports and backups (default `/app/reports/` and `/app/backups/`; keep the trailing slash). |
| `SPRING_PROFILES_ACTIVE` | Spring profile (`prod` in the image). |
| `JAVA_OPTS` | JVM options. |

## 6. Security considerations and best practices

- Credentials are never in the image, the manifests or the compose file: they come from the Secret `mono-jav-mqqsl-db-3-secrets` (on EKS, consider AWS Secrets Manager with the External Secrets Operator or the Secrets Store CSI driver, and IRSA).
- The container runs as a non-root user (uid 1000).
- Use TLS to the database and to ElastiCache; restrict security groups.
- Scan images (ECR scan on push). The pom still declares log4j-core 2.14.1 and commons-collections 3.2.1, which have known vulnerabilities; they were not part of the containerization blockers and should be upgraded.
- Source code `BookingService` still holds constants for a database user and password; they are not used by the datasource, and should be removed.
- Replace the host `*.example.com` and add TLS (ACM certificate annotation) to the ingress.

## 7. Java notes

- **JVM settings**: `JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8 -Duser.timezone=UTC"`. With the 1Gi pod limit, `-Xmx512m` leaves room for metaspace, threads and buffers; to give the heap more, raise the limit and `-Xmx` together (or drop `-Xmx`/`-Xms` so that `MaxRAMPercentage=75.0` rules). Java 8 (eclipse-temurin:8-jdk-alpine) supports `UseContainerSupport` from 8u191. The entrypoint is `sh -c "exec java $JAVA_OPTS -jar /app/app.jar"`, so java receives SIGTERM for a graceful shutdown.
- **Spring profiles**: `SPRING_PROFILES_ACTIVE=prod` in the image; override it in the Deployment `env`. There is only `application.properties`, so any profile is valid.
- **Health endpoints** (Spring Boot Actuator, added for the containerization): `/actuator/health`, `/actuator/health/liveness` (liveness probe) and `/actuator/health/readiness` (readiness probe). The liveness and readiness groups only depend on the application state, not on the database or Redis. The ALB health check uses `/actuator/health/readiness`.
- Sessions use Spring Session on Redis (30 minutes) and the `bookings` cache uses Redis with a 10-minute TTL; no sticky sessions are needed.

## 8. Troubleshooting

**Pod failures**
- `kubectl get pods -n mono-jav-mqqsl-db-3`, `kubectl describe pod <pod> -n mono-jav-mqqsl-db-3`, `kubectl logs <pod> -n mono-jav-mqqsl-db-3`.
- `ImagePullBackOff`: check the image URI and that the node role can read ECR (`AmazonEC2ContainerRegistryReadOnly`).
- `CrashLoopBackOff` at start: usually `DB_PASSWORD` missing from the Secret (`Could not resolve placeholder`) or the database/Redis not reachable.
- `OOMKilled`: raise the memory limit and `-Xmx`.
- Readiness failing: the application starts in about 30-60 s; raise `initialDelaySeconds`.

**Service issues**: `kubectl get endpoints -n mono-jav-mqqsl-db-3` must list the pods; the selector is `app: mono-jav-mqqsl-db-3`; `kubectl port-forward svc/mono-jav-mqqsl-db-3-service 8080:80 -n mono-jav-mqqsl-db-3`.

**Ingress problems**: `kubectl describe ingress mono-jav-mqqsl-db-3-ingress -n mono-jav-mqqsl-db-3`; check that the AWS Load Balancer Controller runs (`kubectl get pods -n kube-system`), that subnets carry the `kubernetes.io/role/elb` tag, and that DNS points the host to the ALB.

## 9. Scaling and management

- Scale: `kubectl scale deployment/mono-jav-mqqsl-db-3 --replicas=4 -n mono-jav-mqqsl-db-3`.
- HPA (needs metrics-server): `kubectl autoscale deployment mono-jav-mqqsl-db-3 --cpu-percent=70 --min=2 --max=10 -n mono-jav-mqqsl-db-3`.
- Rolling update: set a new image with `kubectl set image deployment/mono-jav-mqqsl-db-3 mono-jav-mqqsl-db-3=<new image URI> -n mono-jav-mqqsl-db-3` and follow it with `kubectl rollout status`.
- Rollback: `kubectl rollout undo deployment/mono-jav-mqqsl-db-3 -n mono-jav-mqqsl-db-3`; history with `kubectl rollout history`.
- Cluster: `eksctl scale nodegroup --cluster my-cluster --name <nodegroup> --nodes 3`.
- Reports and backups are written to `emptyDir` volumes and are lost when the pod restarts; use a PersistentVolumeClaim (EBS/EFS) if they must be kept.
