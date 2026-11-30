# Deployment guide: Mono-Jav-Mqqsl-db-er3 on GCP GKE

Mono-Jav-Mqqsl-db-er3 (ResortsLite) is a Spring Boot 2.7.18 REST application on Java 8, built with Maven. It listens on port 8080. It keeps its HTTP sessions and its booking cache in Redis (Cloud Memorystore), reads its bookings from a SQL Server database, and writes reports to a directory it gets from the environment.

All names below use `mono-jav-mqqsl-db-er3`.

## 1. Prerequisites and system requirements

- Docker 20.10 or later (local builds, Docker Compose)
- Google Cloud CLI (`gcloud`) and `kubectl` (install with `gcloud components install kubectl`)
- A GCP project with billing, and the APIs Kubernetes Engine and Artifact Registry enabled
- A GKE cluster (Autopilot or Standard) and an Artifact Registry Docker repository
- A Memorystore for Redis instance in the cluster's VPC (sessions and cache) and a reachable SQL Server database
- JDK 8 and Maven 3.8+ only if you build outside Docker
- Resources: each pod requests 250m CPU and 512Mi memory, with limits of 500m and 1Gi

## 2. Local setup with Docker Compose

`docker-compose.yml` holds one service, the application. It starts no database or Redis: you point it at yours through environment variables. Set them in your shell first.

```bash
export SPRING_DATASOURCE_URL='jdbc:sqlserver://<host>:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true'
export DB_USERNAME=<user>
export DB_PASSWORD=<password>
export REDIS_HOST=<redis host>
export PAYMENT_API_URL=http://<payment service>:9090/payments/charge
docker compose up --build
```

The compose file stops with a message when a required variable is not set. The application answers at http://localhost:8080, its health at http://localhost:8080/actuator/health. The volumes `reports-data` and `backups-data` hold `/app/reports` and `/app/backups`.

## 3. Build and push

Run from the repository root.

```bash
./scripts/build-push.sh        # Linux and macOS
scripts\build-push.bat         # Windows
```

The script asks for the registry (1. Google Artifact Registry, 2. Docker Hub), then only that registry's details, then IMAGE_TAG (empty means `latest`). It builds with `docker build -f Dockerfile -t <registry>/<repo>/mono-jav-mqqsl-db-er3:<tag> .`, logs in (`gcloud auth configure-docker <region>-docker.pkg.dev` for Artifact Registry) and pushes. Note the image URI it prints.

## 4. GCP GKE deployment

### 4.1 Cluster setup and kubectl configuration

```bash
gcloud auth login
gcloud config set project <GCP_PROJECT>
gcloud services enable container.googleapis.com artifactregistry.googleapis.com redis.googleapis.com
gcloud artifacts repositories create <repo> --repository-format=docker --location=<region>
gcloud container clusters create-auto <cluster> --region <region>      # or a Standard cluster with --zone <zone>
gcloud container clusters get-credentials <cluster> --zone <zone> --project <GCP_PROJECT>
kubectl cluster-info
```

Create the Memorystore instance in the same VPC and region as the cluster (`gcloud redis instances create ...`); GKE must be VPC-native to reach it. Give the cluster's node service account `roles/artifactregistry.reader` so that it can pull the image.

### 4.2 Deploy

```bash
./scripts/deploy-image.sh      # or scripts\deploy-image.bat
```

The script asks for the GCP project ID, the zone, the cluster name and the image URI, then for each variable ("Enter value for <variable> (or press Enter to skip)"): SPRING_DATASOURCE_URL, REDIS_HOST, REDIS_PORT, PAYMENT_API_URL, and for the credentials DB_USERNAME, DB_PASSWORD and REDIS_AUTH_TOKEN (not echoed). It then:

1. runs `gcloud container clusters get-credentials $CLUSTER_NAME --zone $GCP_ZONE --project $GCP_PROJECT` and `kubectl cluster-info`;
2. applies `kubernetes/namespace.yaml`;
3. creates the Secret `mono-jav-mqqsl-db-er3-secrets` (`kubectl create secret generic ... --dry-run=client -o yaml | kubectl apply -f -`);
4. replaces the `{{...}}` placeholders in `kubernetes/deployment.yaml` with `sed -i.bak` (a skipped optional variable has its env entry removed), and restores the template when it ends;
5. applies deployment, service and ingress in that order;
6. waits with `kubectl rollout status deployment/mono-jav-mqqsl-db-er3 -n mono-jav-mqqsl-db-er3`, shows `kubectl get pods,svc,ingress -n mono-jav-mqqsl-db-er3` and the ingress address.

### 4.3 The manifests

| File | What it holds |
|---|---|
| `kubernetes/namespace.yaml` | Namespace `mono-jav-mqqsl-db-er3`, label `name: mono-jav-mqqsl-db-er3` |
| `kubernetes/deployment.yaml` | Deployment, 2 replicas, container port 8080, env (placeholders for the external services, secretKeyRef for the credentials), resources, liveness and readiness probes, emptyDir volumes for `/app/reports` and `/app/backups`, pods running as user 1000 |
| `kubernetes/service.yaml` | Service `mono-jav-mqqsl-db-er3-service`, ClusterIP, port 80 to 8080 |
| `kubernetes/ingress.yaml` | Ingress `mono-jav-mqqsl-db-er3-ingress`, annotation `kubernetes.io/ingress.class: gce`, host `mono-jav-mqqsl-db-er3.example.com`, path `/` to the service |

The GKE ingress creates a Google Cloud load balancer; it needs several minutes. Point your DNS for the host at its address. The load balancer's own health check defaults to `/` on the serving port, so if `/` does not answer 200 add a BackendConfig with `requestPath: /actuator/health`.

## 5. Configuration management and environment variables

| Variable | Use | Where it comes from |
|---|---|---|
| `APP_PORT` | HTTP port (`server.port`), default 8080 | Deployment env |
| `SPRING_PROFILES_ACTIVE` | Spring profile, `prod` in the image | Deployment env |
| `REPORT_PATH` | Directory for the reports, default `/app/reports` | Deployment env, emptyDir volume |
| `BACKUP_PATH` | Backup directory, default `/app/backups` | Deployment env, emptyDir volume |
| `SPRING_DATASOURCE_URL` | JDBC URL, overrides the url of `application.properties` | Placeholder in deployment.yaml |
| `DB_USERNAME`, `DB_PASSWORD` | Database credentials | Secret `mono-jav-mqqsl-db-er3-secrets` |
| `REDIS_HOST`, `REDIS_PORT` | Redis (Memorystore) address | Placeholders in deployment.yaml |
| `REDIS_AUTH_TOKEN` | Redis AUTH token, may be empty | Secret |
| `PAYMENT_API_URL` | Payment service URL | Placeholder in deployment.yaml |

The reports and backups are written to emptyDir volumes: they are lost when a pod goes away. Use a PersistentVolumeClaim or Cloud Storage if they must last.

## 6. Security considerations and best practices

- No credential is in the image or the manifests: they come from the Secret. For production, prefer Secret Manager with the GKE Secret Manager add-on or the Secrets Store CSI driver, with Workload Identity.
- The container runs as user 1000, not root.
- The old database credentials were in the repository's history and in `BookingService.java`: change them in the database.
- `pom.xml` still holds log4j-core 2.14.1 (Log4Shell) and commons-collections 3.2.1: upgrade them; they were not part of this containerization.
- `BookingService.java` still holds a hardcoded host and credentials in constants it does not use for connecting; the datasource uses the environment.
- The SQL in `BookingService` is built by string concatenation (SQL injection) and the JDBC URL uses `encrypt=false`; fix both before you expose the application.
- Memorystore holds the sessions: enable AUTH and keep it in the VPC.
- Restrict ingress with HTTPS (a Google-managed certificate) and Cloud Armor.

## 7. Java notes

- **JVM settings**: `JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8 -Duser.timezone=UTC"`. The explicit `-Xmx512m` takes priority over MaxRAMPercentage; with the 1Gi limit this leaves room for metaspace, threads and buffers. If you raise the memory limit, raise `-Xmx` (or drop `-Xmx`/`-Xms` so that MaxRAMPercentage=75 applies). Set `JAVA_OPTS` in the Deployment env to override. Java 8u191 and later supports container limits.
- **Start**: `exec java $JAVA_OPTS -jar app.jar`: java is the first process, receives SIGTERM, and Spring shuts down.
- **Profiles**: `SPRING_PROFILES_ACTIVE=prod` is set in the image and the Deployment. The project has no profile-specific files; set another profile through the environment.
- **Health endpoints**: spring-boot-starter-actuator provides `/actuator/health`; with `management.endpoint.health.probes.enabled=true` it also provides `/actuator/health/liveness` (liveness probe) and `/actuator/health/readiness` (readiness probe), on port 8080. The overall `/actuator/health` also reports the database and Redis. The readiness probe starts after 30 s and the liveness probe after 60 s.
- The application needs `REDIS_HOST` to start: `spring.redis.host=${REDIS_HOST}`.

## 8. Troubleshooting (GKE)

- **Pod failures**: `kubectl get pods -n mono-jav-mqqsl-db-er3`, `kubectl describe pod <pod> -n mono-jav-mqqsl-db-er3`, `kubectl logs <pod> -n mono-jav-mqqsl-db-er3`. `ImagePullBackOff`: the image URI is wrong or the nodes cannot read Artifact Registry. `CrashLoopBackOff` with "Could not resolve placeholder": a variable is missing (`REDIS_HOST`, `DB_USERNAME`, `DB_PASSWORD`). `OOMKilled`: raise the memory limit and `-Xmx`. Probes failing: the database or Redis cannot be reached, or start-up takes longer than the initial delay.
- **Service issues**: `kubectl get endpoints mono-jav-mqqsl-db-er3-service -n mono-jav-mqqsl-db-er3`: no endpoints means no ready pod or a selector that does not match `app: mono-jav-mqqsl-db-er3`. Test with `kubectl port-forward svc/mono-jav-mqqsl-db-er3-service 8080:80 -n mono-jav-mqqsl-db-er3`.
- **Ingress problems**: `kubectl describe ingress mono-jav-mqqsl-db-er3-ingress -n mono-jav-mqqsl-db-er3`. An address appears after a few minutes; backends stay `UNHEALTHY` until the load balancer's health check gets a 200 (see 4.3); check the firewall allows Google's health-check ranges 130.211.0.0/22 and 35.191.0.0/16.
- **GKE specifics**: on Autopilot the pods must have resource requests (they have); Memorystore needs a VPC-native cluster in the same network.

## 9. Scaling and management

```bash
kubectl scale deployment/mono-jav-mqqsl-db-er3 --replicas=4 -n mono-jav-mqqsl-db-er3
kubectl autoscale deployment mono-jav-mqqsl-db-er3 --cpu-percent=65 --min=2 --max=10 -n mono-jav-mqqsl-db-er3   # HPA
kubectl set image deployment/mono-jav-mqqsl-db-er3 mono-jav-mqqsl-db-er3=<new image URI> -n mono-jav-mqqsl-db-er3   # rolling update
kubectl rollout status deployment/mono-jav-mqqsl-db-er3 -n mono-jav-mqqsl-db-er3
kubectl rollout history deployment/mono-jav-mqqsl-db-er3 -n mono-jav-mqqsl-db-er3
kubectl rollout undo deployment/mono-jav-mqqsl-db-er3 -n mono-jav-mqqsl-db-er3                                # rollback
```

Because the sessions are in Redis, any replica can serve any request, so scaling and rolling updates do not log users out.
