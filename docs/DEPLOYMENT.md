# ResortsLite — Deployment guide (Docker, Azure ACR and Azure AKS)

ResortsLite is a Spring Boot 2.7.18 REST application (booking API) on Java 8, built with Maven and packaged as a runnable jar. It uses SQL Server (JDBC, JPA) and Redis (HTTP sessions and the booking cache), both external services reached through environment variables. This guide covers only the application's own container.

## 1. Prerequisites and system requirements

| Tool | Use |
|---|---|
| Docker 20.10+ | build and run the image locally |
| Docker Compose v2 | local run (`docker compose`) |
| Azure CLI (`az`) | ACR login, AKS credentials |
| kubectl 1.25+ | deploy to AKS |
| An Azure subscription | ACR, AKS, Azure Cache for Redis, SQL Server |

Runtime needs per pod: 250m CPU / 512Mi memory requested, 500m CPU / 1Gi limit. An SQL Server database and a Redis instance must be reachable from the container.

## 2. Local setup with Docker Compose

`docker-compose.yml` has one service, `resortslite`. It reads credentials from the shell that runs compose; none is written in the file.

```bash
export DB_HOST=<sql-server-host>
export DB_USERNAME=<db-user>
export DB_PASSWORD=<db-password>
export REDIS_HOST=<redis-host>
export REDIS_PASSWORD=<redis-password>
docker compose up --build
```

The application listens on http://localhost:8080. Health: http://localhost:8080/actuator/health/liveness and `/actuator/health/readiness`. Reports and backups go to the named volumes `resortslite-reports` and `resortslite-backups`.

## 3. Build and push

Run both scripts from the repository root.

- Linux and macOS: `./scripts/build-push.sh`
- Windows: `scripts\build-push.bat`

The script asks for the registry (1 Azure ACR, 2 Docker Hub), then that registry's details, then `IMAGE_TAG` (empty means `latest`). It runs `docker build -f Dockerfile -t <registry>/<repo>:<tag> .`, logs in (`az acr login --name $ACR_NAME` for ACR) and pushes. The image name is `resortslite`. The final line gives the image URI to use for the deployment.

## 4. Azure AKS deployment

### 4.1 Prerequisites and cluster setup

```bash
az login
az account set --subscription <subscription-id>
az group create --name <resource-group> --location <region>
az acr create --resource-group <resource-group> --name <acr-name> --sku Standard
az aks create --resource-group <resource-group> --name <cluster-name> \
  --node-count 2 --enable-managed-identity --attach-acr <acr-name> \
  --enable-addons ingress-appgw --appgw-name <gateway-name> --appgw-subnet-cidr 10.225.0.0/16 \
  --generate-ssh-keys
```

`--attach-acr` lets the cluster pull from your ACR; `ingress-appgw` installs the Application Gateway Ingress Controller (AGIC) used by `ingress.yaml`. Create an Azure Cache for Redis (TLS port 6380) and an SQL Server reachable from the AKS virtual network.

### 4.2 kubectl configuration

```bash
az aks get-credentials --resource-group <resource-group> --name <cluster-name>
kubectl cluster-info
```

### 4.3 Deploy

- Linux and macOS: `./scripts/deploy-image.sh`
- Windows: `scripts\deploy-image.bat`

The script asks for the resource group, the cluster name, the image URI (registry, repository and tag) and each environment variable ("Enter value for <variable> (or press Enter to skip)"; a skipped value takes its default). Credentials are asked without echo and go into the Secret. It then: runs `az aks get-credentials`, checks `kubectl cluster-info`, applies `namespace.yaml`, creates the Secret `resortslite-secrets` (`kubectl create secret generic ... --dry-run=client -o yaml | kubectl apply -f -`), replaces the `{{PLACEHOLDER}}` values in `deployment.yaml` with sed (the template is restored when the script ends), applies `deployment.yaml`, `service.yaml` and `ingress.yaml`, waits with `kubectl rollout status deployment/resortslite -n resortslite`, shows `kubectl get pods,svc,ingress -n resortslite` and prints the address of the ingress.

### 4.4 The manifests

| File | Content |
|---|---|
| `kubernetes/namespace.yaml` | Namespace `resortslite`, label `name: resortslite` |
| `kubernetes/deployment.yaml` | Deployment `resortslite`, 2 replicas, container port 8080, image `{{IMAGE_URI}}`, env vars (placeholders for the external services, `secretKeyRef` into `resortslite-secrets` for `DB_USERNAME`, `DB_PASSWORD`, `REDIS_PASSWORD`), resources (250m/512Mi requests, 500m/1Gi limits), liveness and readiness probes on the actuator, `emptyDir` volumes for `/app/reports` and `/app/backups` |
| `kubernetes/service.yaml` | Service `resortslite-service`, ClusterIP, port 80 to 8080 |
| `kubernetes/ingress.yaml` | Ingress `resortslite-ingress`, class `azure/application-gateway`, host `resortslite.example.com`, path `/` to `resortslite-service:80`; the Application Gateway health probe uses `/actuator/health/readiness` |

Point the DNS record of `resortslite.example.com` at the address the script prints, or change the host in `ingress.yaml`.

### 4.5 Troubleshooting

- Pod failures: `kubectl get pods -n resortslite`, `kubectl describe pod <pod> -n resortslite`, `kubectl logs <pod> -n resortslite`. `ImagePullBackOff` means the cluster cannot pull from ACR (`az aks update -g <rg> -n <cluster> --attach-acr <acr>`) or the image URI is wrong. `CrashLoopBackOff` at start-up usually means the SQL Server is unreachable or the credentials are wrong: with `spring.jpa.hibernate.ddl-auto=update` Hibernate connects to the database when the application starts. `CreateContainerConfigError` means the Secret `resortslite-secrets` is missing a key.
- Readiness failing: check `/actuator/health/readiness` from inside the pod (`kubectl exec`) or with `kubectl port-forward deployment/resortslite 8080:8080 -n resortslite`.
- Service problems: `kubectl get endpoints resortslite-service -n resortslite` must list the pod IPs; the selector is `app: resortslite`.
- Ingress problems: `kubectl describe ingress resortslite-ingress -n resortslite`; check that the AGIC add-on runs (`kubectl get pods -n kube-system | grep ingress-appgw`) and that the backend health in the Application Gateway is healthy.
- Sessions lost or 500 on `/api/bookings/create`: Redis is unreachable. Azure Cache for Redis needs `REDIS_PORT=6380` and `REDIS_SSL=true`, and a firewall rule for the AKS subnet.

### 4.6 Scaling and management

```bash
kubectl scale deployment/resortslite --replicas=4 -n resortslite
kubectl autoscale deployment resortslite --cpu-percent=70 --min=2 --max=6 -n resortslite   # HPA
az aks scale --resource-group <rg> --name <cluster> --node-count 3
kubectl set image deployment/resortslite resortslite=<registry>/resortslite:<new-tag> -n resortslite   # rolling update
kubectl rollout status deployment/resortslite -n resortslite
kubectl rollout history deployment/resortslite -n resortslite
kubectl rollout undo deployment/resortslite -n resortslite                                  # rollback
```

Because sessions live in Redis, any replica serves any user and rolling updates do not log users out.

## 5. Configuration management and environment variables

| Variable | Purpose | Default |
|---|---|---|
| `APP_PORT` | HTTP port (`server.port`) | 8080 |
| `SPRING_PROFILES_ACTIVE` | Spring profile | `prod` |
| `DB_HOST`, `DB_PORT`, `DB_NAME` | SQL Server host, port and database | host required, 1433, ResortsDB |
| `DB_USERNAME`, `DB_PASSWORD` | SQL Server credentials (Secret) | required |
| `REDIS_HOST`, `REDIS_PORT`, `REDIS_SSL` | Redis for sessions and the booking cache | host required, 6379 locally (6380 on AKS), false locally (true on AKS) |
| `REDIS_PASSWORD` | Redis access key (Secret) | required in compose and on AKS |
| `REPORT_BASE_PATH`, `BACKUP_PATH` | writable folders for reports and backups | `/app/reports/`, `/app/backups/` |
| `PAYMENT_API_URL` | payment service used in the report message | `http://payment-svc:9090/payments/charge` |
| `PAYMENT_ENDPOINT`, `INVENTORY_ENDPOINT`, `NOTIFICATION_ENDPOINT` | internal service endpoints (`app.*.endpoint`) | see `application.properties` |
| `JAVA_OPTS` | JVM options | see section 7 |

The files in `/app/reports` and `/app/backups` are on `emptyDir` volumes in AKS and are lost when a pod is rescheduled: mount an Azure Files persistent volume there if reports must be kept.

## 6. Security considerations and best practices

- Credentials only live in the Kubernetes Secret `resortslite-secrets` (created by `deploy-image.sh` from values typed at run time) and in the environment of the shell that runs Docker Compose. Never commit them. For production, prefer Azure Key Vault with the Secrets Store CSI driver and Workload Identity.
- The container runs as the non-root user 1000; the image holds no build tools and no package manager.
- Use a private ACR with `--attach-acr`; pin image tags instead of `latest`.
- Use TLS for Redis (port 6380). The JDBC URL sets `encrypt=false;trustServerCertificate=true`, taken over unchanged from the original configuration: enable encryption and certificate validation for production.
- Known weaknesses of the code base that were out of scope for this containerization: log4j-core 2.14.1 (CVE-2021-44228), commons-collections 3.2.1 (CVE-2015-6420), SQL built by string concatenation in `BookingService`, MD5 confirmation codes, and the unused `DB_USER` and `DB_PASS` constants in `BookingService`. Fix them before exposing the service.
- Add a TLS listener on the Application Gateway (certificate in Key Vault) and restrict the SQL Server and Redis firewalls to the AKS subnet.

## 7. Java notes

- **JVM settings** (`JAVA_OPTS` in the Dockerfile): `-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8 -Duser.timezone=UTC`. Java 8 (Corretto 8u191+) honours container limits. When both `-Xmx` and `MaxRAMPercentage` are set, `-Xmx` wins; with the 1Gi limit the 512m heap leaves room for metaspace, threads and buffers. To use more memory, raise the limit and `-Xmx` together (heap about 50 to 75 percent of the limit) by overriding `JAVA_OPTS` in the Deployment env. `TZ=UTC`, `LANG=C.UTF-8` and `LC_ALL=C.UTF-8` are set. The entrypoint is `sh -c "exec java $JAVA_OPTS -jar /app/app.jar"`, so java receives SIGTERM and shuts down gracefully.
- **Spring profiles**: `SPRING_PROFILES_ACTIVE` defaults to `prod`; the project has no profile-specific files, so it only selects the profile name. Set another value in the Deployment to use another profile.
- **Health endpoints**: the application had none, so `spring-boot-starter-actuator` was added. `management.endpoint.health.probes.enabled=true` and `management.endpoints.web.exposure.include=health` expose `/actuator/health` (overall, includes the database and Redis), `/actuator/health/liveness` and `/actuator/health/readiness` on the application port 8080. The AKS probes and the Application Gateway use the liveness and readiness endpoints, which do not depend on SQL Server or Redis, so an outage of them does not restart the pods.
- The application serves requests continuously; there is no start-up-only work.
