# Deployment guide: Mono-Jav-Mqqsl-db-1 on Azure AKS

Mono-Jav-Mqqsl-db-1 (ResortsLite) is a Spring Boot 2.7.18 REST application (Java 8, Maven, executable jar). It stores HTTP sessions and a booking cache in Redis (Azure Cache for Redis) and uses SQL Server as its database. The container listens on port 8080 (`APP_PORT`).

Names used below: image, Deployment, namespace and container are `mono-jav-mqqsl-db-1`; the Service is `mono-jav-mqqsl-db-1-service`, the Ingress `mono-jav-mqqsl-db-1-ingress`, the Secret `mono-jav-mqqsl-db-1-secrets`.

## 1. Prerequisites and system requirements

- Docker (to build the image; not needed on the machine that only deploys).
- Azure CLI (`az`), logged in with `az login`, and an Azure subscription (`az account set --subscription <id>`).
- kubectl (`az aks install-cli`).
- An Azure Container Registry (ACR) and an AKS cluster that can pull from it.
- An external SQL Server database and an Azure Cache for Redis instance, reachable from the cluster. Neither is created by this project.
- The AKS cluster needs the Application Gateway Ingress Controller (AGIC) add-on for the ingress.
- Resources per pod: 250m CPU / 512Mi memory requested, 500m CPU / 1Gi limit.

## 2. Local setup with Docker Compose

`docker-compose.yml` starts the application only. Every external service is reached through environment variables, and the credentials are read from the shell that runs compose (nothing is written in the file):

```bash
export SPRING_DATASOURCE_URL='jdbc:sqlserver://<db-host>:1433;databaseName=ResortsDB;encrypt=true'
export DB_USERNAME=<user>
export DB_PASSWORD=<password>
export REDIS_HOST=<redis-host>
export REDIS_ACCESS_KEY=<redis-key>
# optional: REDIS_PORT (6380), REDIS_SSL (true), PAYMENT_API_URL, APP_PORT (8080)
docker compose up --build
```

The volumes `reports-data` and `backups-data` hold `/app/reports` and `/app/backups`. Health check: `http://localhost:8080/actuator/health`.

## 3. Build and push the image

Run from the repository root:

- Linux/macOS: `./scripts/build-push.sh`
- Windows: `scripts\build-push.bat`

Both ask for the registry (1. Azure ACR, 2. Docker Hub), then the details of the chosen one, then `IMAGE_TAG` (empty means `latest`). They build with `docker build -f Dockerfile -t <registry>/<repo>:<tag> .`, log in (`az acr login --name <ACR_NAME>` for ACR) and push. The printed image URI is the one `deploy-image` asks for.

## 4. Azure AKS: cluster setup and kubectl configuration

```bash
az group create --name <resource-group> --location <region>
az acr create --resource-group <resource-group> --name <acr-name> --sku Standard
az aks create --resource-group <resource-group> --name <cluster> --node-count 2 \
  --attach-acr <acr-name> --enable-addons ingress-appgw \
  --appgw-name <gateway-name> --appgw-subnet-cidr 10.225.0.0/16 --generate-ssh-keys
az aks get-credentials --resource-group <resource-group> --name <cluster>
kubectl cluster-info
```

`--attach-acr` lets the cluster pull the image without an image pull secret. If the cluster exists, use `az aks update --attach-acr <acr-name>`.

## 5. Deploy with the scripts

- Linux/macOS: `./scripts/deploy-image.sh`
- Windows: `scripts\deploy-image.bat`

The script asks for the resource group, the cluster name, the image URI (registry, repository and tag), the values of `SPRING_DATASOURCE_URL`, `REDIS_HOST` and `PAYMENT_API_URL` (Enter skips one; do not skip the first two, the application cannot start without them), and, without echo, the credentials `DB_USERNAME`, `DB_PASSWORD` and `REDIS_ACCESS_KEY`. Then it:

1. runs `az aks get-credentials --resource-group $RESOURCE_GROUP --name $CLUSTER_NAME` and `kubectl cluster-info`;
2. applies `kubernetes/namespace.yaml`;
3. creates the Secret `mono-jav-mqqsl-db-1-secrets` with `kubectl create secret generic ... --dry-run=client -o yaml | kubectl apply -f -`;
4. replaces the `"{{...}}"` placeholders of `deployment.yaml` (the file is restored when the script ends);
5. applies `deployment.yaml`, `service.yaml`, `ingress.yaml` in that order;
6. waits with `kubectl rollout status deployment/mono-jav-mqqsl-db-1 -n mono-jav-mqqsl-db-1`, shows `kubectl get pods,svc,ingress -n mono-jav-mqqsl-db-1` and the host of the ingress.

### The manifests

- `kubernetes/namespace.yaml`: the namespace `mono-jav-mqqsl-db-1`, label `name: mono-jav-mqqsl-db-1`.
- `kubernetes/deployment.yaml`: 2 replicas, one container with `image: "{{IMAGE_URI}}"`, port 8080, plain environment values (`APP_PORT`, `REPORT_BASE_PATH`, `BACKUP_PATH`, the placeholders `SPRING_DATASOURCE_URL`, `REDIS_HOST`, `REDIS_PORT` (fixed to 6380 in deployment.yaml), `PAYMENT_API_URL`), the credentials `DB_USERNAME`, `DB_PASSWORD`, `REDIS_ACCESS_KEY` from the Secret by `secretKeyRef`, resources (requests 250m / 512Mi, limits 500m / 1Gi), `emptyDir` volumes for `/app/reports` and `/app/backups`, and probes on the actuator health endpoints.
- `kubernetes/service.yaml`: ClusterIP service, port 80 to container port 8080.
- `kubernetes/ingress.yaml`: AGIC ingress (`kubernetes.io/ingress.class: azure/application-gateway`) for `mono-jav-mqqsl-db-1.example.com`, path `/`, to the service on port 80. Change the host to your own domain.

## 6. Configuration and environment variables

| Variable | Use | Kind |
|---|---|---|
| `APP_PORT` | HTTP port (`server.port`), default 8080 | plain |
| `SPRING_DATASOURCE_URL` | JDBC URL of the SQL Server database (overrides `spring.datasource.url`) | plain, placeholder |
| `DB_USERNAME`, `DB_PASSWORD` | database login | Secret |
| `REDIS_HOST`, `REDIS_PORT`, `REDIS_SSL` | Azure Cache for Redis (6380 and TLS by default) | plain |
| `REDIS_ACCESS_KEY` | Redis access key | Secret |
| `PAYMENT_API_URL` | payment service endpoint, read by `BookingService` | plain, placeholder |
| `REPORT_BASE_PATH`, `BACKUP_PATH` | report and backup directories (defaults `/app/reports/`, `/app/backups/`) | plain |
| `SPRING_PROFILES_ACTIVE` | Spring profile, `prod` in the image | plain |
| `JAVA_OPTS` | JVM options | plain |

The application sessions (Spring Session, 30 minutes) and the booking cache are in Redis, so the replicas share them and a pod restart loses nothing. The reports and backups are written on `emptyDir` volumes: they are lost when a pod is replaced. Mount a persistent volume or use Azure Blob Storage when they must be kept.

## 7. Security considerations and best practices

- Credentials are only in the Kubernetes Secret, which the script creates from values typed at run time. Do not put them in files, images or compose files. Consider the Azure Key Vault Secrets Store CSI Driver with Workload Identity to feed the Secret from Key Vault.
- The container runs as a non-root user. No package manager or health tool is installed in the runtime image.
- Use TLS: add a certificate to the Application Gateway ingress; use `encrypt=true` in the JDBC URL with a trusted certificate (the former `trustServerCertificate=true` setting remains in `application.properties` unless the URL is overridden).
- Restrict the Redis firewall to the AKS subnet and the database to the cluster network.
- Keep dependencies updated: `pom.xml` still declares log4j-core 2.14.1 and commons-collections 3.2.1, which have known vulnerabilities, and the code builds SQL by string concatenation and uses MD5. These were not part of this containerization and should be fixed before production.
- Kubernetes Secrets are only base64 encoded: enable encryption at rest and RBAC.

## 8. Java notes

- Image: build on `maven:3.8.6-openjdk-8-slim`, run on `eclipse-temurin:8-jre`; the jar is a Spring Boot executable jar started with `java -jar`.
- JVM settings (`JAVA_OPTS`): `-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0`, `-Dfile.encoding=UTF-8 -Duser.timezone=UTC`; `TZ=UTC`, `LANG=C.UTF-8`. The pod limit is 1Gi: `-Xmx512m` leaves room for metaspace, threads and buffers. If you raise the memory limit, raise `-Xmx` or drop it and rely on `MaxRAMPercentage`. On Java 8 update 191 or later, container support is on by default. The entry point runs `exec java`, so Java receives SIGTERM and Spring shuts down gracefully.
- Spring profiles: `SPRING_PROFILES_ACTIVE=prod` is set; the project has no profile-specific files, so any profile uses `application.properties`. Override it with a Deployment env entry if you add some.
- Health: Spring Boot Actuator was added for the platform checks. `/actuator/health` is the general health, `/actuator/health/liveness` is used by the livenessProbe (start delay 60 s) and `/actuator/health/readiness` by the readinessProbe (start delay 30 s). Only `health` is exposed. The general health also reports the database and Redis, so use it to diagnose, not as a probe.

## 9. Troubleshooting

Pod failures:
- `kubectl get pods -n mono-jav-mqqsl-db-1`, `kubectl describe pod <pod> -n mono-jav-mqqsl-db-1`, `kubectl logs <pod> -n mono-jav-mqqsl-db-1`.
- `ImagePullBackOff`: the cluster cannot pull from ACR; check `az aks update --attach-acr`, and the image URI and tag.
- `CrashLoopBackOff`: look at the logs; a wrong `SPRING_DATASOURCE_URL`, `DB_USERNAME` or `DB_PASSWORD` stops the start. A missing Secret gives `CreateContainerConfigError`.
- Readiness probe failing: the application did not start within 30 s; raise `initialDelaySeconds`.
- `OOMKilled`: raise the memory limit and `-Xmx` together.
- Requests that create bookings fail with Redis errors: check `REDIS_HOST`, `REDIS_PORT` (6380), TLS and the Redis firewall.

Service issues:
- `kubectl get endpoints mono-jav-mqqsl-db-1-service -n mono-jav-mqqsl-db-1` must list the pod IPs; empty means the pods are not ready or the selector `app: mono-jav-mqqsl-db-1` does not match.
- Test from inside the cluster: `kubectl port-forward svc/mono-jav-mqqsl-db-1-service 8080:80 -n mono-jav-mqqsl-db-1`.

Ingress problems:
- `kubectl describe ingress mono-jav-mqqsl-db-1-ingress -n mono-jav-mqqsl-db-1`; the address stays empty when the AGIC add-on is not enabled (`az aks show ... --query addonProfiles.ingressApplicationGateway`).
- The host `mono-jav-mqqsl-db-1.example.com` needs a DNS record to the gateway address, or send a `Host` header with curl.
- Check the Application Gateway backend health in the Azure portal; the probe path it uses should answer 200.

## 10. Scaling and management

- Manual: `kubectl scale deployment/mono-jav-mqqsl-db-1 --replicas=4 -n mono-jav-mqqsl-db-1`.
- HPA: `kubectl autoscale deployment mono-jav-mqqsl-db-1 --cpu-percent=70 --min=2 --max=10 -n mono-jav-mqqsl-db-1`. The cluster autoscaler adds nodes: `az aks update --enable-cluster-autoscaler --min-count 2 --max-count 5 ...`.
- Rolling update: set a new image with `kubectl set image deployment/mono-jav-mqqsl-db-1 mono-jav-mqqsl-db-1=<new-image-uri> -n mono-jav-mqqsl-db-1` and follow with `kubectl rollout status`.
- Rollback: `kubectl rollout history deployment/mono-jav-mqqsl-db-1 -n mono-jav-mqqsl-db-1`, then `kubectl rollout undo deployment/mono-jav-mqqsl-db-1 -n mono-jav-mqqsl-db-1`.
- Upgrade the cluster with `az aks upgrade`; with 2 replicas and Redis-backed sessions the users stay logged in.
