# ResortsLite deployment guide (AWS EKS)

ResortsLite is a Spring Boot 2.7.18 web application on Java 8, built with Maven and packaged as a runnable jar. It listens on port 8080. It uses an in-memory H2 database (as configured by the project) and has no credentials.

## 1. Prerequisites and system requirements

- Docker 20.10 or later (for local builds and Docker Compose).
- AWS CLI v2, configured with `aws configure` or SSO.
- kubectl matching the cluster version (within one minor version).
- eksctl, to create the cluster.
- IAM permissions: `ecr:*` on the repository (create, push), `eks:DescribeCluster`, and the right to create the cluster or to be mapped into it (an EKS access entry or the `aws-auth` ConfigMap).
- The AWS Load Balancer Controller installed in the cluster, because `ingress.yaml` uses `kubernetes.io/ingress.class: alb`.
- Memory: each pod requests 512Mi and is limited to 1Gi, with 250m CPU requested and 500m limit.

## 2. Local setup with Docker Compose

```bash
docker compose up --build
```

The application is at http://localhost:8080 and its health is at http://localhost:8080/actuator/health. Compose runs one service (`resortslite`). The `./config` folder is mounted read-only at `/app/config`; Spring Boot loads `application.properties` from it through `SPRING_CONFIG_ADDITIONAL_LOCATION`. The reports, backups and logs are in named volumes.

## 3. Build and push

Run both scripts from the repository root.

- Linux and macOS: `./scripts/build-push.sh`
- Windows: `scripts\build-push.bat`

They ask for the registry (1. AWS ECR, 2. Docker Hub), then the registry details, then `IMAGE_TAG` (empty means `latest`). For ECR they log in with `aws ecr get-login-password`, create the repository when it is missing, and push. The image name is `resortslite`.

## 4. Deploy to AWS EKS

### 4.1 Create the cluster and configure kubectl

```bash
eksctl create cluster --name resortslite-cluster --region us-east-1 --nodes 2 --node-type t3.medium
aws eks update-kubeconfig --region us-east-1 --name resortslite-cluster
kubectl cluster-info
```

Install the AWS Load Balancer Controller (Helm chart `eks/aws-load-balancer-controller`) following the AWS documentation.

### 4.2 Run the deployment script

- Linux and macOS: `./scripts/deploy-image.sh`
- Windows: `scripts\deploy-image.bat`

The script asks for the region, the cluster name, the full image URI and the values of `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT` and `APP_NOTIFICATION_ENDPOINT` (Enter keeps the default from `application.properties`). It configures kubectl, replaces the `{{...}}` placeholders in `kubernetes/deployment.yaml`, applies the manifests in order, creates the `resortslite-spring-config` ConfigMap, waits for the rollout and shows the pods, the service and the ingress. Note that it edits `kubernetes/deployment.yaml` in place; restore the placeholders (for example from version control) before running it again.

The application has no credential (the H2 datasource has an empty password), so the script creates no Secret. If you add a credential, store it in a Secret named `resortslite-secrets` and reference it with `valueFrom.secretKeyRef`.

### 4.3 The manifests

- `kubernetes/namespace.yaml`: the namespace `resortslite`.
- `kubernetes/deployment.yaml`: 2 replicas of the container `resortslite`, port 8080, resource requests and limits, liveness and readiness probes on `/actuator/health`, the ConfigMap mounted at `/app/config`, and `emptyDir` volumes for `/app/reports`, `/app/backups` and `/app/logs`.
- `kubernetes/service.yaml`: `resortslite-service`, ClusterIP, port 80 to container port 8080.
- `kubernetes/ingress.yaml`: `resortslite-ingress`, an internet-facing ALB, host `resortslite.example.com`, path `/` to the service. Change the host to your domain.

### 4.4 Rollback

```bash
kubectl rollout undo deployment/resortslite -n resortslite
```

## 5. Configuration management and environment variables

| Variable | Purpose | Default |
|---|---|---|
| `SPRING_PROFILES_ACTIVE` | Spring profile | `default` |
| `JAVA_OPTS` | JVM options | see section 8 |
| `SPRING_CONFIG_ADDITIONAL_LOCATION` | extra config folder | `optional:file:/app/config/` |
| `APP_REPORT_BASE_PATH` (`app.report.base-path`) | where reports are written | `/app/reports/` |
| `APP_BACKUP_PATH` (`app.backup.path`) | backup folder | `/app/backups/` |
| `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT`, `APP_NOTIFICATION_ENDPOINT` | external services | values from `application.properties` |

The paths are read with `@Value`, so a mounted ConfigMap (or an environment variable) overrides them. The report paths are inside the container; use a PersistentVolumeClaim or S3 if reports must outlive a pod.

## 6. Security considerations and best practices

- The container runs as a non-root user. Do not run it as root.
- Keep credentials in Kubernetes Secrets (or AWS Secrets Manager), never in the image or in manifests.
- The H2 console is enabled in `application.properties` (`/h2-console`); disable it for production.
- `pom.xml` declares log4j-core 2.14.1 (CVE-2021-44228) and commons-collections 3.2.1 (CVE-2015-6420). They were not in scope of this job, so upgrade them before production.
- Push images to a private ECR repository and enable image scanning.
- Restrict the ingress with security groups or WAF, and use HTTPS with an ACM certificate (`alb.ingress.kubernetes.io/certificate-arn`).

## 7. Troubleshooting (EKS)

- Pod failures: `kubectl get pods -n resortslite`, `kubectl describe pod <pod> -n resortslite`, `kubectl logs <pod> -n resortslite`. `ImagePullBackOff` means the node role cannot read ECR or the image URI is wrong. `CrashLoopBackOff` or failing probes: check the logs and the memory limit (OOMKilled).
- Service issues: `kubectl get endpoints -n resortslite`; no endpoints means the pods are not ready or the selector `app: resortslite` does not match.
- Ingress problems: `kubectl describe ingress resortslite-ingress -n resortslite`; no address means the AWS Load Balancer Controller is missing or its IAM role lacks permissions. Check that the subnets are tagged for ELB use.
- kubectl cannot connect: run `aws eks update-kubeconfig` again and check your IAM access to the cluster.

## 8. Scaling and management

- Manual scaling: `kubectl scale deployment/resortslite -n resortslite --replicas=3`.
- HPA (needs metrics-server): `kubectl autoscale deployment resortslite -n resortslite --cpu-percent=70 --min=2 --max=6`.
- Rolling update: set a new image with `kubectl set image deployment/resortslite resortslite=<new-image-uri> -n resortslite` and watch with `kubectl rollout status`.
- History and rollback: `kubectl rollout history deployment/resortslite -n resortslite`, `kubectl rollout undo ...`.
- Nodes: `eksctl scale nodegroup --cluster <name> --name <nodegroup> --nodes <n>`.
- Note: the application keeps bookings and sessions in memory (H2 in memory, an HTTP session, a static cache), so with 2 replicas each pod has its own data.

## 9. Java notes

- JVM settings (`JAVA_OPTS`): `-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0`. The container limit is 1Gi. With Java 8 (8u191 or later), `UseContainerSupport` is on by default. Note that when `-Xmx` is set explicitly it takes precedence over `MaxRAMPercentage`; to size the heap from the limit, remove `-Xmx` and `-Xms`. Leave at least 25% of the limit for metaspace, threads and native memory.
- `TZ=UTC`, `LANG=C.UTF-8` and `-Dfile.encoding=UTF-8` are set in the image.
- The entrypoint is `sh -c "exec java $JAVA_OPTS -jar /app/app.jar"`, so java is the first process and receives SIGTERM for a graceful shutdown.
- Spring profiles: set `SPRING_PROFILES_ACTIVE` (for example `prod`) and provide `application-prod.properties` in the mounted ConfigMap. The project has only the default `application.properties`.
- Health endpoint: the Spring Boot Actuator (`spring-boot-starter-actuator`, added for the platform's health checks) serves `/actuator/health` on port 8080. The Kubernetes liveness and readiness probes and the ALB health check use it.
