# ResortsLite deployment guide (Docker and Azure AKS)

ResortsLite is a Spring Boot 2.7.18 REST API (Java 8, Maven, executable jar) for resort bookings. It listens on port 8080 (`APP_PORT`), stores its data in SQL Server, and keeps HTTP sessions and its booking cache in Redis. It is packaged as one container image (`resortslite`) and deployed to Azure AKS with `kubectl`. This guide covers only the application's own container: the SQL Server database and Redis (for example Azure Cache for Redis) are external services reached through environment variables.

## 1. Prerequisites and system requirements

- Docker 20.10 or later (build and local run). Linux containers.
- Azure CLI (`az`), signed in with `az login`, and an Azure subscription.
- `kubectl` 1.25 or later.
- An Azure Container Registry (ACR) and an AKS cluster with the Application Gateway Ingress Controller (AGIC) add-on.
- A reachable SQL Server database and a Redis instance (Azure Cache for Redis uses TLS on port 6380).
- For local builds without Docker: JDK 8 and Maven 3.8+.
- Pods request 250m CPU and 512Mi memory, with limits of 500m CPU and 1Gi memory. Plan nodes for at least 2 replicas.

## 2. Local setup with Docker Compose

`docker-compose.yml` has one service, `resortslite`. Compose reads the credentials from the environment of your shell; nothing is stored in the file.

```bash
export DB_HOST=sqlserver.example.com
export DB_USERNAME=<db user>
export DB_PASSWORD=<db password>
export REDIS_HOST=<redis host>
export REDIS_PASSWORD=<redis key>
# optional: DB_PORT (1433), DB_NAME (ResortsDB), REDIS_PORT (6380), REDIS_SSL (true), PAYMENT_API_URL
docker compose up --build
curl http://localhost:8080/actuator/health
```

For a Redis without TLS (for example a local one) set `REDIS_PORT=6379` and `REDIS_SSL=false`. Reports and backups are written to the named volumes `resortslite-reports` (`/app/reports`) and `resortslite-backups` (`/app/backups`).

## 3. Build and push the image

Run the scripts from the repository root.

- Linux and macOS: `./scripts/build-push.sh`
- Windows: `scripts\build-push.bat`

They ask for the registry (1. Azure ACR, 2. Docker Hub), then for its details (the ACR name, or the Docker Hub user and password), then for `IMAGE_TAG` (empty means `latest`). They build with `docker build -f Dockerfile -t <registry>/resortslite:<tag> .`, log in (`az acr login --name <ACR_NAME>` for ACR) and push. Note the full image URI that they print; `deploy-image` asks for it.

## 4. Deploy to Azure AKS

### 4.1 Cluster setup and kubectl configuration

```bash
az login
az group create --name <resource-group> --location <region>
az acr create --resource-group <resource-group> --name <acr-name> --sku Standard
az aks create --resource-group <resource-group> --name <cluster> --node-count 2 \
    --attach-acr <acr-name> --enable-addons ingress-appgw \
    --appgw-name <gateway-name> --appgw-subnet-cidr 10.225.0.0/16 --generate-ssh-keys
az aks get-credentials --resource-group <resource-group> --name <cluster>
kubectl cluster-info
```

An existing cluster can pull from ACR after `az aks update --resource-group <rg> --name <cluster> --attach-acr <acr-name>`. Add the AGIC add-on to an existing cluster with `az aks enable-addons --addons ingress-appgw ...`.

### 4.2 Run the deployment script

- Linux and macOS: `./scripts/deploy-image.sh`
- Windows: `scripts\deploy-image.bat`

The script asks for the resource group, the AKS cluster name, the image URI, the values of `DB_HOST`, `DB_PORT`, `DB_NAME`, `REDIS_HOST`, `REDIS_PORT`, `REDIS_SSL` and `PAYMENT_API_URL` (each may be skipped), and the credentials `DB_USERNAME`, `DB_PASSWORD` and `REDIS_PASSWORD`. In the `.sh` script the passwords are read without echo (`read -s`); `cmd` cannot hide input, so prefer the `.sh` script where possible. Then it:

1. runs `az aks get-credentials --resource-group $RESOURCE_GROUP --name $CLUSTER_NAME` and `kubectl cluster-info`;
2. applies `kubernetes/namespace.yaml`;
3. creates the Secret `resortslite-secrets` (`kubectl create secret generic ... --dry-run=client -o yaml | kubectl apply -f -`);
4. replaces the `"{{...}}"` placeholders of `kubernetes/deployment.yaml` (the `.sh` restores the file when it ends; the `.bat` renders a temporary copy);
5. applies deployment, service and ingress in that order;
6. waits with `kubectl rollout status deployment/resortslite -n resortslite` and prints `kubectl get pods,svc,ingress -n resortslite` and the ingress address.

### 4.3 The manifests

| File | What it holds |
|---|---|
| `kubernetes/namespace.yaml` | Namespace `resortslite`, label `name: resortslite`. |
| `kubernetes/deployment.yaml` | Deployment `resortslite`, 2 replicas, container port 8080, image `"{{IMAGE_URI}}"`, resources (250m/512Mi requests, 500m/1Gi limits), liveness probe `/actuator/health/liveness`, readiness probe `/actuator/health/readiness`, `emptyDir` volumes for `/app/reports`, `/app/backups` and `/tmp`. Settings come from the `{{...}}` placeholders; `DB_USERNAME`, `DB_PASSWORD` and `REDIS_PASSWORD` come from the Secret `resortslite-secrets`. |
| `kubernetes/service.yaml` | Service `resortslite-service`, ClusterIP, port 80 to container port 8080. |
| `kubernetes/ingress.yaml` | Ingress `resortslite-ingress` with the AGIC annotation `kubernetes.io/ingress.class: azure/application-gateway`, host `resortslite.example.com`, path `/` to `resortslite-service:80`. Point your DNS name at the gateway's public IP, and change the host to your domain. |

### 4.4 Rollback

```bash
kubectl rollout undo deployment/resortslite -n resortslite
kubectl rollout history deployment/resortslite -n resortslite
```

## 5. Configuration and environment variables

| Variable | Purpose | Source in Kubernetes |
|---|---|---|
| `APP_PORT` | HTTP port (`server.port`), default 8080 | env value |
| `DB_HOST`, `DB_PORT`, `DB_NAME` | SQL Server host, port (1433), database (ResortsDB) | placeholders |
| `DB_USERNAME`, `DB_PASSWORD` | SQL Server login | Secret `resortslite-secrets` |
| `REDIS_HOST`, `REDIS_PORT`, `REDIS_SSL` | Redis for sessions and cache (6380, TLS) | placeholders |
| `REDIS_PASSWORD` | Redis access key | Secret `resortslite-secrets` |
| `PAYMENT_API_URL` | payment service URL | placeholder |
| `REPORT_PATH`, `BACKUP_PATH` | report and backup directories (`/app/reports/`, `/app/backups/`) | env values with `emptyDir` volumes |
| `SPRING_PROFILES_ACTIVE` | Spring profile (`prod`) | env value |
| `JAVA_OPTS` | JVM options | image default |

The reports and backups in `emptyDir` volumes are lost when a pod restarts; use an Azure Files PersistentVolumeClaim if they must be kept.

## 6. Security considerations

- Credentials are never in the image or the repository: they are read from the environment, and in Kubernetes from the Secret `resortslite-secrets`. For production consider the Azure Key Vault Secrets Store CSI Driver with Workload Identity.
- The container runs as the non-root user `app` (uid 1001).
- Azure Cache for Redis needs TLS (port 6380); keep `REDIS_SSL=true`.
- Known weaknesses of the application code that were out of scope for this containerization: SQL built by string concatenation, MD5 hashing, `log4j-core` 2.14.1 (Log4Shell) and `commons-collections` 3.2.1 in `pom.xml`, `encrypt=false;trustServerCertificate=true` in the JDBC URL, and database credential constants in `BookingService`. Fix them before production.
- Sessions and booking cache entries are serialized with JDK serialization into Redis; restrict network access to Redis to the AKS subnet.

## 7. Java notes

- JVM settings in the image: `-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0`. With a 1Gi limit, the fixed `-Xmx512m` leaves room for metaspace and threads; to size the heap by the limit instead, override `JAVA_OPTS` without `-Xmx`/`-Xms` (so 75% of the limit is used). Raise the pod limit and the heap together.
- The image starts `java` through `sh -c "exec java $JAVA_OPTS -jar /app/app.jar"`, so the JVM is the first process and gets SIGTERM for a graceful shutdown.
- Spring profiles: `SPRING_PROFILES_ACTIVE` is `prod`; the project has no profile-specific files, so add `application-prod.properties` if needed.
- Health endpoints (spring-boot-starter-actuator, added for the containerization): `/actuator/health` (overall, includes the database and Redis), `/actuator/health/liveness` and `/actuator/health/readiness` (probe groups enabled with `management.endpoint.health.probes.enabled=true`). Kubernetes probes use the last two on port 8080, so a database or Redis outage makes the pod unready without restarting it.
- The application needs the database at start-up (`spring.jpa.hibernate.ddl-auto=update`) and Redis for sessions.

## 8. Troubleshooting

**Pod failures**
- `kubectl get pods -n resortslite`, then `kubectl describe pod <pod> -n resortslite` and `kubectl logs <pod> -n resortslite`.
- `ImagePullBackOff`: the AKS cluster is not attached to the ACR (`az aks update --attach-acr`) or the image URI is wrong.
- `CrashLoopBackOff` with a connection error: check `DB_HOST`, `DB_USERNAME`, `DB_PASSWORD` and that the SQL Server firewall allows the AKS outbound IP.
- `OOMKilled`: raise the memory limit and lower `-Xmx` accordingly.
- Not ready: check `/actuator/health` in the pod (`kubectl exec`/port-forward) to see which component is DOWN (db or redis).

**Service issues**
- `kubectl get endpoints resortslite-service -n resortslite` must list the pod IPs; if empty, the selector `app: resortslite` or the readiness probe fails.
- `kubectl port-forward svc/resortslite-service 8080:80 -n resortslite` to test.

**Ingress problems**
- `kubectl describe ingress resortslite-ingress -n resortslite`; the AGIC add-on must be enabled (`az aks show ... --query addonProfiles.ingressApplicationGateway`).
- Request with the host header: `curl -H "Host: resortslite.example.com" http://<gateway-ip>/actuator/health`.
- The gateway health probe uses `/actuator/health/readiness`.

## 9. Scaling and management

- Manual scale: `kubectl scale deployment/resortslite --replicas=4 -n resortslite`.
- Autoscaling (HPA): `kubectl autoscale deployment resortslite -n resortslite --cpu-percent=70 --min=2 --max=10`. Sessions are in Redis, so replicas are interchangeable. For the cluster itself use `az aks update --enable-cluster-autoscaler --min-count 2 --max-count 5`.
- Rolling updates: `kubectl set image deployment/resortslite resortslite=<new image URI> -n resortslite`, then `kubectl rollout status deployment/resortslite -n resortslite`.
- Rollbacks: `kubectl rollout undo deployment/resortslite -n resortslite`.
- Upgrade the cluster with `az aks upgrade`; the readiness probe and the 2 replicas keep the application available.
