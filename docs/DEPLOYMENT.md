# Deployment guide - Mono-Jav-Mqqsl-db-er2 on AWS EKS

Mono-Jav-Mqqsl-db-er2 (ResortsLite) is a Spring Boot 2.7.18 REST application (Java 8, Maven, port 8080) for resort bookings. This guide covers the container, Docker Compose, the image build, and the Kubernetes deployment on AWS EKS.

The application's own work does not end after start-up: it is a web server and runs until it is stopped.

## 1. Prerequisites and system requirements

| Tool | Use |
|---|---|
| Docker 20.10+ | build the image, run Docker Compose |
| AWS CLI v2 | ECR login, `aws eks update-kubeconfig` |
| kubectl (within one minor version of the cluster) | apply the manifests |
| eksctl | create and manage the EKS cluster |
| Bash (Linux, macOS) or cmd (Windows) | run the scripts under `scripts/` |

External services (not part of this repository, each reached through environment variables):

- a SQL Server database (`SPRING_DATASOURCE_URL`, `DB_USER`, `DB_PASSWORD`);
- a Redis server, for example Amazon ElastiCache for Redis (`REDIS_HOST`, `REDIS_PORT`, `REDIS_SSL`, `REDIS_PASSWORD`). It holds the HTTP sessions (Spring Session) and the booking cache, so the application needs it to serve `/api/bookings/create` and `/api/bookings/status/{id}`;
- the payment service (`PAYMENT_API_URL`).

Pod sizing: requests 250m CPU / 512Mi memory, limits 500m CPU / 1Gi memory.

IAM permissions for the person who deploys: `ecr:GetAuthorizationToken`, `ecr:CreateRepository`, `ecr:DescribeRepositories`, `ecr:BatchCheckLayerAvailability`, `ecr:InitiateLayerUpload`, `ecr:UploadLayerPart`, `ecr:CompleteLayerUpload`, `ecr:PutImage`, `eks:DescribeCluster`, and a mapping of the IAM identity to a Kubernetes role in the cluster (EKS access entry or the `aws-auth` ConfigMap).

## 2. Local setup with Docker Compose

`docker-compose.yml` starts only the application. The database and Redis are not started: point the variables at your own servers. Credentials are read from the shell that runs Compose and are never written in the file.

```bash
export SPRING_DATASOURCE_URL='jdbc:sqlserver://<host>:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true'
export DB_USER=<user>
export DB_PASSWORD=<password>
export REDIS_HOST=<redis host>
# optional: REDIS_PORT, REDIS_SSL, REDIS_PASSWORD, PAYMENT_API_URL, APP_PORT, SPRING_PROFILES_ACTIVE
docker compose up --build
curl http://localhost:8080/actuator/health
```

The named volumes `reports-data` and `backups-data` hold `/app/reports` and `/app/backups`.

## 3. Build and push the image

Run from the repository root.

```bash
./scripts/build-push.sh        # Linux, macOS
scripts\build-push.bat         # Windows
```

The script asks for the registry (1 AWS ECR, 2 Docker Hub), the details of the chosen one (ECR: region and account ID; Docker Hub: user name and password), then `IMAGE_TAG` (empty means `latest`). It builds with `docker build -f Dockerfile -t <registry>/<repo>:<tag> .`, logs in, creates the ECR repository when it is missing, and pushes. The repository name is `mono-jav-mqqsl-db-er2`.

## 4. Configuration management and environment variables

| Variable | Kind | Meaning | Default |
|---|---|---|---|
| `APP_PORT` | plain | HTTP port (`server.port`) | 8080 |
| `SPRING_PROFILES_ACTIVE` | plain | Spring profile | `prod` |
| `SPRING_DATASOURCE_URL` | plain | JDBC URL of the SQL Server database (Spring's relaxed binding overrides `spring.datasource.url`) | value of `application.properties` |
| `DB_USER` | Secret | database user (`spring.datasource.username`) | none, required |
| `DB_PASSWORD` | Secret | database password | none, required |
| `REDIS_HOST` / `REDIS_PORT` / `REDIS_SSL` | plain | Redis endpoint; set `REDIS_SSL=true` for ElastiCache with in-transit encryption | `localhost` / 6379 / false |
| `REDIS_PASSWORD` | Secret | Redis AUTH token | empty |
| `PAYMENT_API_URL` | plain | payment service URL | `http://payment-svc:9090/payments/charge` |
| `REPORT_PATH` | plain | folder for generated reports | `<working dir>/reports` (`/app/reports` in the image) |
| `BACKUP_PATH` | plain | folder for backups | `<working dir>/backups` (`/app/backups` in the image) |

`/app/reports` and `/app/backups` are `emptyDir` volumes in Kubernetes: their content is lost when a pod is replaced. Use a PersistentVolumeClaim (EBS or EFS) if reports must survive.

## 5. Security considerations and best practices

- Credentials are never in the image or in Git: `DB_USER`, `DB_PASSWORD` and `REDIS_PASSWORD` live in the Kubernetes Secret `mono-jav-mqqsl-db-er2-secrets`, created by `deploy-image.sh`. For stronger control use AWS Secrets Manager with the External Secrets Operator.
- The container runs as the non-root user `app` (uid 1001).
- Enable TLS to Redis (`REDIS_SSL=true`) and to the database (the JDBC URL still has `encrypt=false;trustServerCertificate=true`, to be tightened).
- Only `/actuator/health` is exposed by the application.
- Known problems left as they were because they are outside the containerization blockers: the vulnerable `log4j-core` 2.14.1 and `commons-collections` 3.2.1 dependencies, SQL built by string concatenation in `BookingService`, MD5 confirmation codes, hard-coded values still in `BookingService` and the internal endpoints in `application.properties`. Fix them before exposing the service to the internet.
- Restrict the ElastiCache and database security groups to the EKS node or pod security group.

## 6. Java notes

**JVM settings.** The image sets `JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8 -Duser.timezone=UTC"`, `TZ=UTC` and `LANG=C.UTF-8`. With the pod limit of 1Gi, `-Xmx512m` caps the heap at half of it, leaving room for metaspace, threads and buffers. An explicit `-Xmx` wins over `MaxRAMPercentage`; if you raise the memory limit, raise `-Xmx` (override `JAVA_OPTS` in the Deployment `env`) to keep the heap around 50-75 percent of the limit. `UseContainerSupport` needs Java 8u191 or later, which the `eclipse-temurin:8-jre` image has. The JVM is started with `exec`, so it receives SIGTERM and Spring shuts down gracefully (`terminationGracePeriodSeconds: 30`).

**Spring profiles.** `SPRING_PROFILES_ACTIVE` defaults to `prod` in the image; the project has no profile-specific file yet, so every setting comes from `application.properties` and the environment. Change the profile in the Deployment `env`.

**Health endpoints.** `spring-boot-starter-actuator` provides `/actuator/health`, with the probe groups enabled (`management.endpoint.health.probes.enabled=true`): `/actuator/health/liveness` is the liveness probe and `/actuator/health/readiness` the readiness probe, both on port 8080. The liveness group does not depend on the database or Redis, so a database outage does not restart the pods. The whole `/actuator/health` also reports the database and Redis (DOWN when one cannot be reached), useful for diagnosis. The Dockerfile has no `HEALTHCHECK`: the platform probes the endpoints.

Start-up note: Hibernate (`ddl-auto=update`) connects to the database at start-up; the pod does not become ready until the database answers.

## 7. AWS EKS: cluster setup and kubectl configuration

Create a cluster (once):

```bash
eksctl create cluster --name my-cluster --region us-east-1 --nodes 2 --node-type t3.medium
```

Install the AWS Load Balancer Controller (needed by the ingress annotations `kubernetes.io/ingress.class: alb` and `alb.ingress.kubernetes.io/scheme: internet-facing`) by following the AWS documentation (IAM OIDC provider, IAM policy, Helm chart `eks/aws-load-balancer-controller`).

Configure kubectl:

```bash
aws eks update-kubeconfig --region us-east-1 --name my-cluster
kubectl cluster-info
```

## 8. Deploying to Kubernetes

```bash
./scripts/deploy-image.sh      # Linux, macOS
scripts\deploy-image.bat       # Windows
```

The script asks for the region, the cluster name, the image URI (full path with registry and tag), the values of the environment variables (a skipped value takes the default of the table above) and the credentials (hidden where the shell allows). It then configures kubectl, applies `namespace.yaml`, creates the Secret with `kubectl create secret generic mono-jav-mqqsl-db-er2-secrets -n mono-jav-mqqsl-db-er2 --from-literal=... --dry-run=client -o yaml | kubectl apply -f -`, replaces the `{{...}}` placeholders of `deployment.yaml` (and puts the file back as it was afterwards), applies `deployment.yaml`, `service.yaml`, `ingress.yaml`, waits with `kubectl rollout status deployment/mono-jav-mqqsl-db-er2 -n mono-jav-mqqsl-db-er2`, and shows `kubectl get pods,svc,ingress` and the load balancer address.

The manifests:

| File | Content |
|---|---|
| `kubernetes/namespace.yaml` | Namespace `mono-jav-mqqsl-db-er2`, label `name` |
| `kubernetes/deployment.yaml` | Deployment `mono-jav-mqqsl-db-er2`, 2 replicas, container port 8080, environment (placeholders for the database URL, Redis and payment endpoints; Secret references for the credentials), resources (250m/512Mi requests, 500m/1Gi limits), liveness and readiness probes on the actuator, `emptyDir` volumes for reports and backups |
| `kubernetes/service.yaml` | Service `mono-jav-mqqsl-db-er2-service`, ClusterIP, port 80 to 8080 |
| `kubernetes/ingress.yaml` | Ingress `mono-jav-mqqsl-db-er2-ingress`, ALB annotations, host `mono-jav-mqqsl-db-er2.example.com`, path `/` to the service on port 80 |

The Service has no session affinity: sessions are in Redis.

Rollback if a deployment fails:

```bash
kubectl rollout undo deployment/mono-jav-mqqsl-db-er2 -n mono-jav-mqqsl-db-er2
```

## 9. Troubleshooting

**Pod failures**
- `kubectl get pods -n mono-jav-mqqsl-db-er2`, then `kubectl describe pod <pod>` and `kubectl logs <pod>`.
- `ImagePullBackOff`: wrong image URI, or the node role lacks `AmazonEC2ContainerRegistryReadOnly`.
- `CrashLoopBackOff` with `Could not resolve placeholder 'DB_USER'`: the Secret is missing or lacks the key (`kubectl get secret mono-jav-mqqsl-db-er2-secrets -n mono-jav-mqqsl-db-er2 -o yaml`).
- Start-up fails with a SQL Server connection error: check `SPRING_DATASOURCE_URL`, the credentials and the security group.
- `OOMKilled`: raise the memory limit and `-Xmx` together.
- Readiness probe failing: the pod answers 503 on `/actuator/health/readiness` until the context has started; look at the logs. Redis errors on `/api/bookings/create` mean `REDIS_HOST`, `REDIS_SSL` or `REDIS_PASSWORD` are wrong.

**Service issues**
- `kubectl get endpoints mono-jav-mqqsl-db-er2-service -n mono-jav-mqqsl-db-er2` must list the pod IPs; empty means the pods are not ready or the selector `app: mono-jav-mqqsl-db-er2` does not match.
- `kubectl port-forward svc/mono-jav-mqqsl-db-er2-service 8080:80 -n mono-jav-mqqsl-db-er2` then `curl localhost:8080/actuator/health`.

**Ingress problems**
- `kubectl describe ingress mono-jav-mqqsl-db-er2-ingress -n mono-jav-mqqsl-db-er2`; no ADDRESS means the AWS Load Balancer Controller is missing or lacks IAM permissions (check its logs in `kube-system`).
- The rule matches the host `mono-jav-mqqsl-db-er2.example.com`: use a DNS record for it, or `curl -H 'Host: mono-jav-mqqsl-db-er2.example.com' http://<alb-address>/`.
- Targets unhealthy in the ALB: the health check path is `/actuator/health/readiness`.

## 10. Scaling and management

- Manual scaling: `kubectl scale deployment/mono-jav-mqqsl-db-er2 --replicas=4 -n mono-jav-mqqsl-db-er2`.
- Autoscaling (needs metrics-server): `kubectl autoscale deployment mono-jav-mqqsl-db-er2 --cpu-percent=70 --min=2 --max=10 -n mono-jav-mqqsl-db-er2` (an HPA). Because sessions and the cache are in Redis, any replica can serve any request.
- Rolling updates: push a new tag and re-run `deploy-image.sh`, or `kubectl set image deployment/mono-jav-mqqsl-db-er2 mono-jav-mqqsl-db-er2=<new image URI> -n mono-jav-mqqsl-db-er2`; follow with `kubectl rollout status`.
- History and rollback: `kubectl rollout history deployment/mono-jav-mqqsl-db-er2 -n mono-jav-mqqsl-db-er2`, `kubectl rollout undo deployment/mono-jav-mqqsl-db-er2 -n mono-jav-mqqsl-db-er2 [--to-revision=N]`.
- Cluster nodes: `eksctl scale nodegroup --cluster my-cluster --name <nodegroup> --nodes 3`.
