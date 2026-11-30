# Deployment guide: Mono-Jav-Mqqsl-db-e1 (ResortsLite) on GCP GKE

ResortsLite is a Spring Boot 2.7.18 REST application (Java 8, Maven, port 8080) for resort bookings. It keeps its HTTP sessions and its booking cache in Redis (Cloud Memorystore) and uses an in-memory H2 database for the booking table. This guide covers building the image, running it locally and deploying it to Google Kubernetes Engine.

## 1. Prerequisites and system requirements

| Tool | Use |
|---|---|
| Docker 20.10 or later | build and push the image, run docker compose |
| gcloud CLI | authentication, Artifact Registry, GKE credentials |
| kubectl | deploy to the cluster |
| A GCP project with billing | Artifact Registry, GKE, Memorystore |
| A Redis instance (Cloud Memorystore for Redis) | sessions and cache; reachable from the cluster's VPC |

System requirements: 2 CPU and 4 GB of RAM are enough to build the image; each pod requests 250m CPU and 512Mi of memory and is limited to 500m CPU and 1Gi.

The project's code builds with Maven on Java 8 (`mvn -B clean package`). The Dockerfile does this itself, no local Java is needed to build the image.

## 2. Local setup with Docker Compose

`docker-compose.yml` has one service, the application. It does not start Redis or any other service: point it at a Redis you run or reach yourself. The values come from the shell that runs compose; nothing is written in the file.

```bash
export REDIS_HOST=<redis host>
export REDIS_PORT=6379                 # optional, 6379 by default
export REDIS_PASSWORD=<redis AUTH>     # use an empty value if the instance has no AUTH
export PAYMENT_API_URL=<payment endpoint URL>
docker compose up --build
```

The application listens on http://localhost:8080. The named volumes `reports-data` and `backups-data` hold `/app/reports` and `/app/backups`.

## 3. Build and push the image

Run the scripts from the repository root.

```bash
./scripts/build-push.sh        # Linux and macOS
scripts\build-push.bat         # Windows
```

They ask for the registry (1. Google Artifact Registry, 2. Docker Hub), then for the details of the chosen one, then for the image tag (empty means `latest`). For Artifact Registry you give the project ID, the region and the repository; the script runs `gcloud auth configure-docker <region>-docker.pkg.dev`, builds with `docker build -f Dockerfile -t <registry>/mono-jav-mqqsl-db-e1:<tag> .` and pushes. Create the repository once beforehand:

```bash
gcloud artifacts repositories create <repo> --repository-format=docker --location=<region> --project=<project>
```

## 4. Deploy to GKE

### 4.1 Cluster setup and kubectl configuration

```bash
gcloud auth login
gcloud config set project <project>
gcloud container clusters create <cluster> --zone <zone> --num-nodes 2     # or an Autopilot cluster
gcloud container clusters get-credentials <cluster> --zone <zone> --project <project>
kubectl cluster-info
```

The cluster must be VPC-native to reach Memorystore, in the same VPC and region as the Redis instance. Nodes need pull access to Artifact Registry (the default node service account has it for the same project).

### 4.2 Deploy with the script

```bash
./scripts/deploy-image.sh      # Linux and macOS
scripts\deploy-image.bat       # Windows
```

The script asks for the GCP project ID, the zone, the cluster name and the image URI (full path with tag), then for `REDIS_HOST`, `REDIS_PORT`, `PAYMENT_API_URL` (press Enter to skip, the application's own defaults are used) and for the Redis AUTH string `REDIS_PASSWORD`, which is read without echo. It then:

1. configures kubectl with `gcloud container clusters get-credentials`, and checks it with `kubectl cluster-info`;
2. applies `kubernetes/namespace.yaml`;
3. creates the Secret `mono-jav-mqqsl-db-e1-secrets` (key `redis-password`) with `kubectl create secret generic ... --dry-run=client -o yaml | kubectl apply -f -`;
4. replaces the placeholders `{{IMAGE_URI}}`, `{{REDIS_HOST}}`, `{{REDIS_PORT}}` and `{{PAYMENT_API_URL}}` in `kubernetes/deployment.yaml` for the run (the template is restored afterwards);
5. applies deployment, service and ingress in that order;
6. waits with `kubectl rollout status deployment/mono-jav-mqqsl-db-e1 -n mono-jav-mqqsl-db-e1`, shows `kubectl get pods,svc,ingress -n mono-jav-mqqsl-db-e1` and the ingress address.

### 4.3 The manifests

| File | Content |
|---|---|
| `kubernetes/namespace.yaml` | Namespace `mono-jav-mqqsl-db-e1`, label `name: mono-jav-mqqsl-db-e1`. |
| `kubernetes/deployment.yaml` | Deployment with 2 replicas, one container on port 8080, requests 250m / 512Mi and limits 500m / 1Gi, runs as user 1000, liveness probe `/actuator/health/liveness` and readiness probe `/actuator/health/readiness`, `emptyDir` volumes on `/app/reports` and `/app/backups`. `REDIS_PASSWORD` comes from the Secret; the other settings are plain env values. |
| `kubernetes/service.yaml` | Service `mono-jav-mqqsl-db-e1-service`, ClusterIP, port 80 to container port 8080. |
| `kubernetes/ingress.yaml` | Ingress `mono-jav-mqqsl-db-e1-ingress` with the GKE controller (`kubernetes.io/ingress.class: gce`), host `mono-jav-mqqsl-db-e1.example.com`, path `/` to the service on port 80. Change the host to your own domain. |

The GKE load balancer takes its health check from the readiness probe's path. Provisioning the load balancer takes several minutes.

### 4.4 Rollback

```bash
kubectl rollout undo deployment/mono-jav-mqqsl-db-e1 -n mono-jav-mqqsl-db-e1
kubectl rollout history deployment/mono-jav-mqqsl-db-e1 -n mono-jav-mqqsl-db-e1
```

## 5. Configuration management and environment variables

| Variable | Meaning | Default |
|---|---|---|
| `APP_PORT` | HTTP port (`server.port`) | 8080 |
| `REDIS_HOST` | Redis host for sessions and cache | localhost |
| `REDIS_PORT` | Redis port | 6379 |
| `REDIS_PASSWORD` | Redis AUTH string (credential, Kubernetes Secret key `redis-password`) | empty, no AUTH |
| `PAYMENT_API_URL` | payment service URL | `http://payment-svc:9090/payments/charge` |
| `REPORT_PATH` | directory for reports | `/app/reports` |
| `BACKUP_PATH` | directory for backups | `/app/backups` |
| `SPRING_PROFILES_ACTIVE` | Spring profile | `prod` |
| `JAVA_OPTS` | JVM options | see section 7 |

The ports, paths and hosts come from the environment, never from the image. To change a value without a rebuild, edit the env entry in the Deployment and apply it.

## 6. Security considerations and best practices

- The Redis AUTH string is only in the Secret `mono-jav-mqqsl-db-e1-secrets`, never in the image, the manifests or the compose file. For production use Secret Manager with the GKE Secret Manager add-on or the Secrets Store CSI driver and Workload Identity instead of a hand-made Secret.
- The container runs as the non-root user 1000 and the pod has `runAsNonRoot` set.
- Known issues the containerization did not change: `log4j-core` 2.14.1 (CVE-2021-44228) and `commons-collections` 3.2.1 (CVE-2015-6420) are still dependencies; the H2 console is enabled at `/h2-console`; SQL in `BookingService` is built by string concatenation; the class holds hard-coded database constants. Fix these before exposing the service to the internet, or block `/h2-console` at the ingress.
- The booking table is in an in-memory H2 database inside each pod. With 2 replicas each pod has its own data and the data is lost on restart. Move to an external database before relying on the data.
- Memorystore is reachable on a private address only; use AUTH and in-transit encryption where your tier supports it.
- Put TLS on the ingress with a Google-managed certificate before using real data.

## 7. Java notes

JVM settings (`JAVA_OPTS` in the Dockerfile): `-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8`. `-Xmx` sets the heap to 512 MB, which fits the 1Gi limit with room for metaspace, threads and off-heap memory. If you raise the pod memory limit, raise `-Xmx`, or drop `-Xmx` and `-Xms` to let `MaxRAMPercentage=75.0` size the heap from the limit. Java 8 supports container limits from 8u191, which the `amazoncorretto:8` image has. The entry point is `sh -c "exec java $JAVA_OPTS -jar /app/app.jar"`, so java is the first process and gets SIGTERM for a graceful shutdown. `TZ=UTC` and the UTF-8 locale are set.

Spring profile: `SPRING_PROFILES_ACTIVE=prod`. The project has no profile files, so the same `application.properties` applies; add `application-prod.properties` to override values per profile.

Health endpoints (Spring Boot Actuator, same port 8080, added for the platform's probes): `/actuator/health` (overall, includes Redis and database), `/actuator/health/liveness` (liveness probe) and `/actuator/health/readiness` (readiness probe). The probes use the two groups that do not depend on Redis, so a Redis outage does not restart the pods. Only the `health` endpoint is exposed.

Start-up takes about 20 to 40 seconds on 250m CPU; the probes wait 60 s (liveness) and 30 s (readiness).

## 8. Troubleshooting

Pod failures:

```bash
kubectl get pods -n mono-jav-mqqsl-db-e1
kubectl describe pod <pod> -n mono-jav-mqqsl-db-e1
kubectl logs <pod> -n mono-jav-mqqsl-db-e1 --previous
```

- `ImagePullBackOff`: wrong image URI or the nodes cannot read Artifact Registry; check the URI and grant `roles/artifactregistry.reader` to the node service account.
- `CrashLoopBackOff` or probes failing: read the logs; the liveness probe starts after 60 s, a slow start on small CPU may need a larger `initialDelaySeconds`.
- `OOMKilled`: lower `-Xmx` or raise the memory limit.
- Errors with `RedisConnectionFailureException` on `/api/bookings/create`: check `REDIS_HOST`, `REDIS_PORT`, that the cluster is VPC-native and in the same VPC as Memorystore, and the AUTH string.

Service issues:

```bash
kubectl get endpoints mono-jav-mqqsl-db-e1-service -n mono-jav-mqqsl-db-e1
kubectl port-forward svc/mono-jav-mqqsl-db-e1-service 8080:80 -n mono-jav-mqqsl-db-e1
```

No endpoints means no pod is ready: see the readiness probe.

Ingress problems:

```bash
kubectl describe ingress mono-jav-mqqsl-db-e1-ingress -n mono-jav-mqqsl-db-e1
```

- No address after 10 minutes: the Compute Engine API or the load balancer quota may be missing; read the events.
- Backends `UNHEALTHY` in the Cloud console: the health check uses the readiness path; open `/actuator/health/readiness` through a port-forward.
- 404 or 502: use the host `mono-jav-mqqsl-db-e1.example.com` in the Host header (or change the host in the ingress), and wait for the load balancer to finish.

## 9. Scaling and management

```bash
kubectl scale deployment/mono-jav-mqqsl-db-e1 --replicas=4 -n mono-jav-mqqsl-db-e1
kubectl autoscale deployment mono-jav-mqqsl-db-e1 --cpu-percent=65 --min=2 --max=10 -n mono-jav-mqqsl-db-e1
kubectl set image deployment/mono-jav-mqqsl-db-e1 mono-jav-mqqsl-db-e1=<new image URI> -n mono-jav-mqqsl-db-e1
kubectl rollout status deployment/mono-jav-mqqsl-db-e1 -n mono-jav-mqqsl-db-e1
kubectl rollout undo deployment/mono-jav-mqqsl-db-e1 -n mono-jav-mqqsl-db-e1
```

- HPA: the CPU requests (250m) are set, so a CPU-based HorizontalPodAutoscaler works. Because sessions and the booking cache are in Redis, the application scales horizontally; the H2 data does not (see section 6).
- Rolling updates: the Deployment's default strategy replaces pods one at a time and only sends traffic to ready pods.
- Cluster: use GKE Autopilot or the cluster autoscaler (`gcloud container clusters update <cluster> --enable-autoscaling --min-nodes 1 --max-nodes 5 --node-pool default-pool --zone <zone>`) to scale nodes.
