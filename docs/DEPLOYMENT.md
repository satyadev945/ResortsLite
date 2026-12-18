# TEST_CON_APP_DB (ResortsLite) deployment guide for AWS EKS

ResortsLite is a Spring Boot 2.7.18 REST application (Java 8, Maven, port 8080) that uses an Oracle database through JDBC and JPA. This guide covers running it with Docker Compose, building and pushing the image to AWS ECR, and deploying it to AWS EKS.

## 1. Prerequisites and system requirements

- Docker 20.10 or later (to build the image and for the local Compose run).
- AWS CLI v2, configured with `aws configure` or SSO.
- kubectl matching the cluster's Kubernetes version (within one minor version).
- eksctl, to create the cluster (optional when you already have one).
- IAM permissions: `ecr:*` on the repository (create, push), `eks:DescribeCluster` and `eks:ListClusters`, and, for cluster setup, permissions to create EKS, EC2, VPC, IAM roles and EFS file systems.
- An EKS cluster with the AWS Load Balancer Controller (for the ALB Ingress) and the AWS EFS CSI driver (for the data volume).
- An Oracle database reachable from the cluster, supplied by you. This project does not create one.
- Sizing: each pod requests 250m CPU and 512Mi memory, and is limited to 500m CPU and 1Gi memory. Two replicas run by default.

## 2. Local setup with Docker Compose

`docker-compose.yml` runs the application only. The database is external and reached through environment variables.

```bash
export SPRING_DATASOURCE_URL='jdbc:oracle:thin:@db-host:1521:ORCL'
export DB_USERNAME='<user>'
export DB_PASSWORD='<password>'
docker compose up --build
```

The application listens on http://localhost:8080 and the health endpoint is http://localhost:8080/actuator/health. Compose stops with an error when `SPRING_DATASOURCE_URL`, `DB_USERNAME` or `DB_PASSWORD` is not set. The named volume `app-data` is mounted at `/app/data` (DATA_PATH).

## 3. Build and push the image

Run the scripts from the repository root.

- Linux and macOS: `./scripts/build-push.sh`
- Windows: `scripts\build-push.bat`

The script asks for the registry (1. AWS ECR, 2. Docker Hub), then for that registry's details and the IMAGE_TAG (empty means `latest`). For ECR it logs in with `aws ecr get-login-password`, creates the repository when it is missing, then pushes. It prints the full image URI at the end; you need it for the deployment.

## 4. Configuration and environment variables

- `DB_USERNAME`: database user (`spring.datasource.username`). From the Kubernetes Secret `test-con-app-db-secrets`.
- `DB_PASSWORD`: database password (`spring.datasource.password`), required. From the same Secret.
- `SPRING_DATASOURCE_URL`: JDBC URL of the Oracle database. A deployment.yaml placeholder.
- `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT`, `APP_NOTIFICATION_ENDPOINT`: the values of `app.payment.endpoint`, `app.inventory.endpoint` and `app.notification.endpoint`. Placeholders in deployment.yaml.
- `SPRING_PROFILES_ACTIVE`: the Spring profile. A placeholder in deployment.yaml.
- `DATA_PATH`: base directory of the report and backup files, default `/app/data`. Set in the Dockerfile and in deployment.yaml.
- `JAVA_OPTS`: JVM options, with the Dockerfile default.

The files the application writes (monthly reports under `$DATA_PATH/reports/`, backup path `$DATA_PATH/backups/nightly/`) used to be hard-coded absolute paths (`/var/legacy/reports/`, `C:\ResortBackups\nightly\`). They now come from `DATA_PATH`, and on EKS that directory is an EFS-backed PersistentVolumeClaim.

## 5. Deploying to AWS EKS

### 5.1 Cluster setup and kubectl configuration

```bash
eksctl create cluster --name my-cluster --region us-east-1 --nodes 2
aws eks update-kubeconfig --region us-east-1 --name my-cluster
kubectl cluster-info
```

Install the add-ons the manifests need:

1. AWS Load Balancer Controller (Helm chart `eks/aws-load-balancer-controller`), with its IAM policy through IRSA.
2. AWS EFS CSI driver, as the EKS add-on `aws-efs-csi-driver`, with IRSA permissions for `elasticfilesystem:*` actions.
3. An EFS file system in the cluster's VPC, with a security group that allows NFS (TCP 2049) from the node security groups. Note its ID (`fs-...`).

### 5.2 Run the deployment script

- Linux and macOS: `./scripts/deploy-image.sh`
- Windows: `scripts\deploy-image.bat`

It asks for the AWS region, the cluster name, the image URI and the EFS file system ID, then for each environment variable (Enter skips it and keeps the value of application.properties), and for the database user name and password. The password is read without echo in the `.sh`; in the `.bat` it is shown while typed. It then fills the placeholders in a temporary copy of the manifests, runs `aws eks update-kubeconfig`, checks `kubectl cluster-info`, and applies, in this order: namespace, Secret, StorageClass, PVC, Deployment, Service, Ingress. It waits with `kubectl rollout status deployment/test-con-app-db -n test-con-app-db` and shows pods, services and ingress.

### 5.3 The manifests

- `kubernetes/namespace.yaml`: the namespace `test-con-app-db`.
- `kubernetes/storageclass.yaml`: the `efs.csi.aws.com` StorageClass with EFS access points (placeholder `{{EFS_FILE_SYSTEM_ID}}`); files are owned by uid and gid 1000, the user of the container.
- `kubernetes/pvc.yaml`: a 10Gi ReadWriteMany claim, mounted at `/app/data`.
- `kubernetes/deployment.yaml`: 2 replicas, image `{{IMAGE_URI}}`, port 8080, the environment variables above (the credentials from the Secret `test-con-app-db-secrets`, keys `DB_USERNAME` and `DB_PASSWORD`), requests and limits, and the liveness and readiness probes on `/actuator/health/liveness` and `/actuator/health/readiness`.
- `kubernetes/service.yaml`: ClusterIP service `test-con-app-db-service`, port 80 to 8080.
- `kubernetes/ingress.yaml`: ALB ingress (`kubernetes.io/ingress.class: alb`, `alb.ingress.kubernetes.io/scheme: internet-facing`) for the host `test-con-app-db.example.com`. Point that DNS name at the load balancer, or change the host.

Concurrent writes from several replicas to the same EFS file are not coordinated by the application. The report file names are per month and year, so two replicas generating the same report write the same file.

### 5.4 Rollback

```bash
kubectl rollout undo deployment/test-con-app-db -n test-con-app-db
kubectl rollout history deployment/test-con-app-db -n test-con-app-db
```

## 6. Troubleshooting

- Pod failures: `kubectl get pods -n test-con-app-db`, `kubectl describe pod <pod> -n test-con-app-db`, `kubectl logs <pod> -n test-con-app-db`. The application needs the database at start-up (JPA schema update): a wrong `SPRING_DATASOURCE_URL`, user or password keeps the pod from starting. `ImagePullBackOff` means the image URI is wrong or the node role cannot read ECR. `OOMKilled` means the 1Gi limit is too low for the JVM settings. `Pending` with a PVC event means the EFS driver or the file system ID is wrong.
- Service issues: `kubectl get endpoints test-con-app-db-service -n test-con-app-db` must list pod addresses; empty means the pods are not ready or the selector `app: test-con-app-db` does not match.
- Ingress problems: `kubectl describe ingress test-con-app-db-ingress -n test-con-app-db`. No address means the AWS Load Balancer Controller is not installed or its role lacks permissions; check `kubectl logs -n kube-system deployment/aws-load-balancer-controller`. Subnets need the tag `kubernetes.io/role/elb`.
- EKS: `aws eks describe-cluster --name <cluster>` shows the cluster state; the aws-auth ConfigMap or access entries decide who may use kubectl.
- Volume problems: if the application cannot write to `/app/data`, check the EFS security group (port 2049) and the access point permissions.

## 7. Scaling and management

- Manual: `kubectl scale deployment/test-con-app-db -n test-con-app-db --replicas=4`.
- HPA (needs the metrics server): `kubectl autoscale deployment test-con-app-db -n test-con-app-db --cpu-percent=70 --min=2 --max=6`.
- Rolling update: `kubectl set image deployment/test-con-app-db test-con-app-db=<new image URI> -n test-con-app-db`, then watch with `kubectl rollout status`.
- Nodes: `eksctl scale nodegroup`, Cluster Autoscaler or Karpenter.
- The application keeps HTTP sessions and a booking cache in memory (not part of this change), so with several replicas a request may land on a pod that does not hold the session; use sticky sessions on the ALB or move the state out before relying on scaling.

## 8. Security considerations and best practices

- The credentials are only in the Kubernetes Secret `test-con-app-db-secrets`, created by the deploy script from what you type. No password is in the image, the repository or the manifests. Consider AWS Secrets Manager with the Secrets Store CSI driver.
- The container runs as the non-root user `app` (uid 1000).
- Scan the image (ECR scanning). The pom still declares log4j-core 2.14.1 (CVE-2021-44228) and commons-collections 3.2.1; they were outside this task and should be upgraded before production.
- The other endpoints in application.properties are plain HTTP defaults; use TLS endpoints in production.
- Restrict the ECR and EKS IAM permissions to what is needed; use IRSA for pods; put the ALB behind HTTPS (add an ACM certificate annotation) and WAF.

## 9. Java notes

- Image: build stage `maven:3.8.6-openjdk-8-slim`, runtime `eclipse-temurin:8-jre`, runnable jar built by spring-boot-maven-plugin, started with `java -jar`.
- JVM settings, in `JAVA_OPTS`: `-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0`. A fixed `-Xmx512m` takes precedence over the percentage; with the 1Gi limit this leaves room for metaspace and threads. To use more memory, raise the limits and `-Xmx` together (keep the heap near 50 to 75 percent of the limit), or drop `-Xmx` and `-Xms` to let `MaxRAMPercentage` size the heap. Java 8u191 and later is container aware.
- `TZ=UTC`, `LANG=C.UTF-8`, `-Dfile.encoding=UTF-8`.
- Spring profiles: set `SPRING_PROFILES_ACTIVE` (default `default`); the project has only `application.properties`.
- Health: the application had no health endpoint, so `spring-boot-starter-actuator` was added. `/actuator/health` is the overall status (it includes the database, so it is DOWN when Oracle is unreachable). `management.endpoint.health.probes.enabled=true` adds `/actuator/health/liveness` and `/actuator/health/readiness`, which the Kubernetes probes and the ALB health check use. They answer from the start of the process on port 8080 for as long as it runs.
- Graceful shutdown: the entrypoint uses `exec java`, so the JVM receives SIGTERM from Kubernetes.
