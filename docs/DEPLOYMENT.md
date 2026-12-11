# resortslite - Deployment Guide (Azure AKS)

ResortsLite is a Spring Boot 2.7.18 REST application on Java 8, built with Maven and packaged as a runnable jar. It listens on port 8080 and uses a SQL Server database (reached through environment variables).

## 1. Prerequisites and system requirements

- Docker 20.10 or later (for building and for local runs with Docker Compose)
- Azure CLI (`az`), logged in with `az login`
- kubectl (`az aks install-cli` installs it)
- An Azure subscription, an Azure Container Registry (ACR) and an AKS cluster with the Application Gateway Ingress Controller (AGIC) add-on
- Pods ask for 250m CPU / 512Mi memory and are limited to 500m CPU / 1Gi memory, so each node needs that room for 2 replicas
- A reachable SQL Server database; the database is not part of this deployment

## 2. Local setup with Docker Compose

`docker-compose.yml` runs only the application. Provide the settings in the shell that runs compose:

```bash
export SPRING_DATASOURCE_URL='jdbc:sqlserver://<host>:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true'
export DB_PASSWORD='<your password>'
docker compose up --build
```

Optional: `SPRING_DATASOURCE_USERNAME` (default `admin`), `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT`, `APP_NOTIFICATION_ENDPOINT`, `SPRING_PROFILES_ACTIVE`, `JAVA_OPTS`. Reports and backups are kept in the named volumes `resortslite-reports` and `resortslite-backups`. The health endpoint is `http://localhost:8080/actuator/health`.

## 3. Build and push the image

Run from the repository root:

```bash
./scripts/build-push.sh        # Linux and macOS
scripts\build-push.bat         # Windows
```

The script asks for the registry (1. Azure ACR, 2. Docker Hub), the registry details and `IMAGE_TAG` (empty means `latest`). It builds with `docker build -f Dockerfile -t <registry>/resortslite:<tag> .`, logs in (`az acr login --name $ACR_NAME` for ACR) and pushes. The result is the image URI for the deploy script.

## 4. Deploy to Azure AKS

```bash
./scripts/deploy-image.sh      # Linux and macOS
scripts\deploy-image.bat       # Windows
```

The script asks for the resource group, the AKS cluster name, the image URI, the value of each environment variable (press Enter to keep the application's configured default) and the database password (hidden). Then it:

1. runs `az aks get-credentials --resource-group $RESOURCE_GROUP --name $CLUSTER_NAME` and `kubectl cluster-info`;
2. fills the `{{...}}` placeholders in `kubernetes/deployment.yaml` (the file is restored afterwards);
3. applies `namespace.yaml`, creates the Secret `resortslite-secrets` (key `DB_PASSWORD`), then applies `deployment.yaml`, `service.yaml` and `ingress.yaml`;
4. waits with `kubectl rollout status deployment/resortslite -n resortslite` and shows `kubectl get pods,svc,ingress -n resortslite`.

### Cluster setup and kubectl configuration

```bash
az group create --name <rg> --location <region>
az acr create --resource-group <rg> --name <acr> --sku Standard
az aks create --resource-group <rg> --name <cluster> --node-count 2 \
  --attach-acr <acr> --enable-addons ingress-appgw --appgw-name <gw> \
  --appgw-subnet-cidr 10.225.0.0/16 --generate-ssh-keys
az aks get-credentials --resource-group <rg> --name <cluster>
kubectl cluster-info
```

`--attach-acr` lets the cluster pull from your ACR.

### The manifests

- `kubernetes/namespace.yaml`: Namespace `resortslite`, label `name: resortslite`.
- `kubernetes/deployment.yaml`: Deployment `resortslite`, 2 replicas, container port 8080, requests 250m / 512Mi, limits 500m / 1Gi. The environment holds `SPRING_DATASOURCE_URL`, `SPRING_DATASOURCE_USERNAME`, `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT`, `APP_NOTIFICATION_ENDPOINT` (placeholders filled by the script), `REPORT_BASE_PATH=/app/reports/`, `BACKUP_PATH=/app/backups/`, and `DB_PASSWORD` from the Secret `resortslite-secrets`. `emptyDir` volumes are mounted at `/app/reports` and `/app/backups` (writable, lost when the pod goes; use an Azure Files or Disk PVC to keep reports). Liveness and readiness probes call `/actuator/health` on port 8080.
- `kubernetes/service.yaml`: Service `resortslite-service`, ClusterIP, port 80 to 8080.
- `kubernetes/ingress.yaml`: Ingress `resortslite-ingress` with `kubernetes.io/ingress.class: azure/application-gateway`, host `resortslite.example.com`, path `/` to `resortslite-service:80`. Change the host to your DNS name.

## 5. Configuration and environment variables

| Variable | Purpose | Source |
| --- | --- | --- |
| `DB_PASSWORD` | database password (`spring.datasource.password=${DB_PASSWORD}`) | Secret `resortslite-secrets` |
| `SPRING_DATASOURCE_URL` | JDBC URL | deployment env |
| `SPRING_DATASOURCE_USERNAME` | database user | deployment env |
| `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT`, `APP_NOTIFICATION_ENDPOINT` | service endpoints (`app.*.endpoint`) | deployment env |
| `REPORT_BASE_PATH` | directory for generated reports (default `/app/reports/`) | deployment env |
| `BACKUP_PATH` | backup directory (default `/app/backups/`) | deployment env |
| `SPRING_PROFILES_ACTIVE` | Spring profile | image / deployment env |
| `JAVA_OPTS` | JVM flags | image |

## 6. Security considerations

- The database password is only in the Secret and in the shell that runs compose; it is not in the image or the repository. Prefer Azure Key Vault with the Secrets Store CSI driver for production.
- The container runs as the non-root user `app`.
- Known risks that were not in scope for this containerization: `log4j-core` 2.14.1 (Log4Shell) and `commons-collections` 3.2.1 in `pom.xml`; SQL built by string concatenation and MD5 in `BookingService`; the constants `DB_HOST`, `DB_USER` and `DB_PASS` still in `BookingService.java`; `encrypt=false;trustServerCertificate=true` in the JDBC URL. Fix them before production.
- ConfigMaps and env values are not encrypted; keep credentials in Secrets.
- Sessions (`HttpSession`) and the booking cache are held in the pod's memory; with 2 replicas, requests may reach a pod that does not hold them.
- The actuator exposes only `health` by default over HTTP; do not expose more endpoints without protection.

## 7. Java notes

- JVM settings in the image: `JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8 -Duser.timezone=UTC"`. On a 1Gi limit, `-Xmx512m` leaves room for metaspace and threads. If you raise the memory limit, raise `-Xmx` (or drop it and rely on `MaxRAMPercentage`). Change the value with the `JAVA_OPTS` environment variable.
- `TZ=UTC`, `LANG=C.UTF-8`. The image starts `java` through `exec`, so the JVM gets SIGTERM and Spring shuts down gracefully.
- Spring profiles: `SPRING_PROFILES_ACTIVE` (default `default`); the project has only `application.properties`. Logging level: `LOGGING_LEVEL_ROOT`.
- Health: `spring-boot-starter-actuator` was added for the probes; `/actuator/health` answers on port 8080 and includes the database check, so the probes report the pod not ready while SQL Server is unreachable. The application also needs the database at start-up (`spring.jpa.hibernate.ddl-auto=update`).
- The Dockerfile has no HEALTHCHECK; Kubernetes uses the probes.

## 8. Troubleshooting

- Pod failures: `kubectl get pods -n resortslite`, `kubectl describe pod <pod> -n resortslite`, `kubectl logs <pod> -n resortslite`. `ImagePullBackOff`: check the image URI and that the ACR is attached (`az aks update -n <cluster> -g <rg> --attach-acr <acr>`). `CrashLoopBackOff`: usually a wrong `SPRING_DATASOURCE_URL` or `DB_PASSWORD`, or the database is unreachable from the cluster. Restarts at start-up: raise `initialDelaySeconds`.
- Service issues: `kubectl get endpoints resortslite-service -n resortslite` must list pod IPs; if empty, the pods are not ready or the selector `app: resortslite` is wrong.
- Ingress problems: `kubectl describe ingress resortslite-ingress -n resortslite`; check that the AGIC add-on is enabled (`az aks show -n <cluster> -g <rg> --query addonProfiles.ingressApplicationGateway`), that the host resolves to the gateway's public IP, and that the Application Gateway health probe on `/actuator/health` is healthy (502 means unhealthy back end).
- Rollback: `kubectl rollout undo deployment/resortslite -n resortslite`.

## 9. Scaling and management

- Manual: `kubectl scale deployment/resortslite --replicas=4 -n resortslite`.
- HPA: `kubectl autoscale deployment resortslite -n resortslite --cpu-percent=70 --min=2 --max=6`. Cluster autoscaler: `az aks update -g <rg> -n <cluster> --enable-cluster-autoscaler --min-count 2 --max-count 5`.
- Rolling updates: run the build script with a new tag, then the deploy script; or `kubectl set image deployment/resortslite resortslite=<new image> -n resortslite`. Watch with `kubectl rollout status`; history with `kubectl rollout history deployment/resortslite -n resortslite`.
- Remove the deployment: `kubectl delete namespace resortslite`.
