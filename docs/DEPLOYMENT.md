# M-mono-Jv-Mqs-2 (ResortsLite) - Deployment Guide for AWS EKS

Spring Boot 2.7.18 application on Java 8, built with Maven, packaged as one executable jar and run in a container on Amazon EKS.

## 1. Prerequisites and system requirements

- Docker 20.10 or later (to build the image)
- AWS CLI v2, configured with `aws configure` or SSO
- kubectl, within one minor version of the cluster
- eksctl (to create the cluster)
- IAM permissions: `ecr:*` on the repository (create, push), `eks:DescribeCluster`, `eks:ListClusters`, and cluster access through an EKS access entry or the `aws-auth` ConfigMap; for the cluster setup `eksctl` needs permissions for CloudFormation, EC2, IAM and EKS
- An external SQL Server database reachable from the cluster VPC (the application does not ship one)
- Build machine: 2 GB free memory; runtime per pod: 512Mi request, 1Gi limit, 250m to 500m CPU

## 2. Local setup with Docker Compose

Compose starts only the application. The database is external and reached through environment variables.

```bash
export SPRING_DATASOURCE_URL='jdbc:sqlserver://<host>:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true'
export SPRING_DATASOURCE_USERNAME='<user>'
export DB_PASSWORD='<password>'
docker compose up --build
```

The application listens on http://localhost:8080 and its health endpoint is http://localhost:8080/actuator/health. Reports, backups and logs use the named volumes `reports-data`, `backups-data` and `logs-data`.

## 3. Build and push the image

From the repository root:

```bash
./scripts/build-push.sh        # Linux and macOS
scripts\build-push.bat         # Windows
```

The script asks for the registry (1. AWS ECR, 2. Docker Hub), the registry details, then IMAGE_TAG (empty means `latest`). It runs `docker build -f Dockerfile -t <registry>/<repo>:<tag> .`, logs in (for ECR: `aws ecr get-login-password ... | docker login --username AWS --password-stdin`), creates the ECR repository if it is missing and pushes the image. Image and repository names are lower-cased with each run of characters other than a-z and 0-9 turned into one hyphen (`m-mono-jv-mqs-2`).

## 4. AWS EKS cluster setup and kubectl configuration

```bash
eksctl create cluster --name my-cluster --region us-east-1 --nodes 2 --node-type t3.medium
aws eks update-kubeconfig --region us-east-1 --name my-cluster
kubectl cluster-info
```

The Ingress needs the AWS Load Balancer Controller (annotations `kubernetes.io/ingress.class: alb`, `alb.ingress.kubernetes.io/scheme: internet-facing`). Install it following the AWS documentation (IAM OIDC provider, IAM policy, Helm chart `eks/aws-load-balancer-controller`). Nodes need permission to pull from ECR (the default managed node role has it).

## 5. Deploy

```bash
./scripts/deploy-image.sh      # Linux and macOS
scripts\deploy-image.bat       # Windows
```

The script asks for the AWS region, the cluster name, the full image URI (registry, repository and tag), a value for each environment variable (press Enter to keep the application's default) and the DB_PASSWORD (hidden). It then:

1. runs `aws eks update-kubeconfig --region $AWS_REGION --name $CLUSTER_NAME` and `kubectl cluster-info`;
2. applies `kubernetes/namespace.yaml`;
3. creates the Secret `m-mono-jv-mqs-2-secrets` (`kubectl create secret generic ... --dry-run=client -o yaml | kubectl apply -f -`);
4. replaces the `"{{...}}"` placeholders of `deployment.yaml` (the .sh restores the template when it ends; the .bat renders a temporary copy);
5. applies deployment, service and ingress, waits with `kubectl rollout status deployment/m-mono-jv-mqs-2 -n m-mono-jv-mqs-2`, and shows `kubectl get pods,svc,ingress -n m-mono-jv-mqs-2` and the load balancer address.

### The manifests

- `namespace.yaml`: Namespace `m-mono-jv-mqs-2` with the label `name: m-mono-jv-mqs-2`.
- `deployment.yaml`: 2 replicas; one container with `image: "{{IMAGE_URI}}"`, port 8080, resources (requests 250m / 512Mi, limits 500m / 1Gi), liveness and readiness probes (httpGet `/actuator/health` on 8080), environment variables for the datasource, the three service endpoints and the report paths, `DB_PASSWORD` from the Secret, and `emptyDir` volumes at `/app/reports`, `/app/backups` and `/app/logs`.
- `service.yaml`: ClusterIP `m-mono-jv-mqs-2-service`, port 80 to container port 8080.
- `ingress.yaml`: ALB Ingress for the host `m-mono-jv-mqs-2.example.com`, path `/` (Prefix) to the service on port 80. Change the host to your domain.

## 6. Configuration management and environment variables

| Variable | Purpose | Source |
|---|---|---|
| `DB_PASSWORD` | database password, read by `spring.datasource.password=${DB_PASSWORD}` | Kubernetes Secret `m-mono-jv-mqs-2-secrets` |
| `SPRING_DATASOURCE_URL` | JDBC URL (overrides `spring.datasource.url`) | placeholder in deployment.yaml |
| `SPRING_DATASOURCE_USERNAME` | database user | placeholder in deployment.yaml |
| `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT`, `APP_NOTIFICATION_ENDPOINT` | service endpoints (`app.*.endpoint`) | placeholders in deployment.yaml |
| `REPORT_PATH` | directory for generated reports (default `/app/reports`) | deployment.yaml |
| `BACKUP_PATH` | backup directory (default `/app/backups`) | deployment.yaml |
| `SPRING_PROFILES_ACTIVE` | Spring profile (`prod` in the image) | placeholder in deployment.yaml |
| `JAVA_OPTS` | JVM options | Dockerfile default |

`REPORT_PATH` and `BACKUP_PATH` replaced the former hard-coded paths (`/var/legacy/reports/` and `C:\ResortBackups\nightly\`). The paths are on `emptyDir` volumes, so generated reports are lost when a pod is replaced; mount a PersistentVolumeClaim (EBS or EFS) at `/app/reports` if they must be kept.

## 7. Security considerations and best practices

- The database password is never in the image or in git: it comes from a Kubernetes Secret (consider AWS Secrets Manager with the Secrets Store CSI driver, or External Secrets). The password that used to be in `application.properties` was in source control and should be rotated.
- The container runs as a non-root user (uid 1001).
- `pom.xml` still declares log4j-core 2.14.1 (Log4Shell) and commons-collections 3.2.1; these are not part of this containerization but should be upgraded before production.
- The application still calls plain HTTP endpoints and keeps booking state in the HTTP session and an in-memory cache; with 2 replicas, session and cache data are not shared between pods.
- The database URL uses `encrypt=false;trustServerCertificate=true`; enable TLS for production.
- Restrict ECR access with IAM, scan images (ECR scan on push), and use NetworkPolicies and a private subnet for the database.

## 8. Java notes

- Build: `maven:3.8.6-openjdk-8-slim`; runtime: `eclipse-temurin:8-jre`. The jar is a Spring Boot executable jar, started with `java -jar`.
- JVM settings: `JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0"`. Java 8 (8u191 and later) honours container limits. Note that an explicit `-Xmx512m` wins over `MaxRAMPercentage`; with the 1Gi limit, leave about 40 percent of memory for metaspace, threads and off-heap. To use more heap, raise the limit and `-Xmx` together, or drop `-Xmx` and `-Xms` and rely on the percentage. Override with the `JAVA_OPTS` environment variable.
- The entrypoint is `sh -c "exec java $JAVA_OPTS -jar /app/app.jar"`: java is the first process and receives SIGTERM for a graceful shutdown.
- Spring profiles: `SPRING_PROFILES_ACTIVE` is `prod` in the image; the project has only `application.properties`, so no profile file is applied until you add one.
- Health: `spring-boot-starter-actuator` was added and exposes `/actuator/health` on port 8080 (the application port). The liveness and readiness probes and the ALB health check use it. The health result includes the database, so the pod is not ready while the database is unreachable.
- Time zone and charset: `TZ=UTC`, `LANG=C.UTF-8`, `-Dfile.encoding=UTF-8`.

## 9. Troubleshooting

Pod failures:
- `kubectl get pods -n m-mono-jv-mqs-2`, `kubectl describe pod <pod> -n m-mono-jv-mqs-2`, `kubectl logs <pod> -n m-mono-jv-mqs-2`.
- `ImagePullBackOff`: wrong image URI or the node role lacks ECR read access.
- `CrashLoopBackOff` or failing probes: usually the database is unreachable or `DB_PASSWORD` is wrong (the datasource fails at start-up); check the logs and the security groups between the nodes and SQL Server.
- `Could not resolve placeholder 'DB_PASSWORD'`: the Secret is missing; check `kubectl get secret m-mono-jv-mqs-2-secrets -n m-mono-jv-mqs-2`.
- `OOMKilled`: raise the memory limit and `-Xmx` together.

Service issues:
- `kubectl get endpoints m-mono-jv-mqs-2-service -n m-mono-jv-mqs-2` must list pod addresses; if empty, the pods are not ready or the selector `app: m-mono-jv-mqs-2` does not match.
- `kubectl port-forward svc/m-mono-jv-mqs-2-service 8080:80 -n m-mono-jv-mqs-2` then open http://localhost:8080/actuator/health.

Ingress problems:
- `kubectl describe ingress m-mono-jv-mqs-2-ingress -n m-mono-jv-mqs-2`; no ADDRESS means the AWS Load Balancer Controller is missing or lacks IAM permissions (`kubectl logs -n kube-system deployment/aws-load-balancer-controller`).
- Point DNS for the host to the ALB hostname (CNAME or Route 53 alias); the host in `ingress.yaml` is `m-mono-jv-mqs-2.example.com`.
- Unhealthy targets: the ALB health check path is `/actuator/health`.

EKS access: `aws sts get-caller-identity` must be an identity allowed on the cluster; re-run `aws eks update-kubeconfig`.

## 10. Scaling and management

- Manual: `kubectl scale deployment/m-mono-jv-mqs-2 --replicas=4 -n m-mono-jv-mqs-2`.
- HPA (needs metrics-server): `kubectl autoscale deployment m-mono-jv-mqs-2 --cpu-percent=70 --min=2 --max=6 -n m-mono-jv-mqs-2`. Use the Cluster Autoscaler or Karpenter for nodes.
- Rolling update: push a new tag, then `kubectl set image deployment/m-mono-jv-mqs-2 m-mono-jv-mqs-2=<new image URI> -n m-mono-jv-mqs-2` and `kubectl rollout status deployment/m-mono-jv-mqs-2 -n m-mono-jv-mqs-2`.
- Rollback: `kubectl rollout undo deployment/m-mono-jv-mqs-2 -n m-mono-jv-mqs-2`; history with `kubectl rollout history deployment/m-mono-jv-mqs-2 -n m-mono-jv-mqs-2`.
- Clean up: `kubectl delete namespace m-mono-jv-mqs-2`.
