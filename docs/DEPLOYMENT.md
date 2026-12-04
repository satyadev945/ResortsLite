# ResortsLite — Deployment Guide

## Target Platform: AWS EKS

This document covers deploying the **ResortsLite** Spring Boot application on
**Amazon Elastic Kubernetes Service (EKS)**.

---

## Prerequisites

| Tool | Version |
|---|---|
| AWS CLI | 2.x |
| kubectl | 1.27+ |
| eksctl | 0.150+ |
| Docker | 24.x |
| Java (build only) | JDK 8 |
| Maven (build only) | 3.8+ |

### IAM Permissions Required

The deploying IAM principal needs:

- `AmazonEC2ContainerRegistryFullAccess` — to create repositories and push images
- `AmazonEKSClusterPolicy` — to configure kubectl
- `AmazonEKSWorkerNodePolicy` — to manage worker nodes
- `AmazonEKS_CNI_Policy` — for the VPC CNI plugin
- `AmazonEKSLoadBalancerControllerIAMPolicy` — for the AWS Load Balancer Controller

---

## Local Setup with Docker Compose

For local development and testing:

```bash
# Set required environment variables
export DB_HOST=localhost
export DB_USERNAME=sa
export DB_PASSWORD=YourStrong!Passw0rd

# Build and start
docker-compose up --build
```

The application will be available at `http://localhost:8080`.

Health check: `http://localhost:8080/actuator/health`

---

## Build and Push to AWS ECR

### Linux / macOS

```bash
./scripts/build-push.sh
```

### Windows

```cmd
scripts\build-push.bat
```

The script will prompt for:

1. AWS region (e.g. `us-east-1`)
2. AWS account ID
3. ECR repository name (default: `resortslite`)
4. Image tag (default: `latest`)

It will then:

- Log in to AWS ECR
- Create the ECR repository if it doesn't exist
- Build the Docker image using the multi-stage Dockerfile
- Push the image to ECR

---

## Deploy to AWS EKS

### 1. Create an EKS Cluster

```bash
eksctl create cluster \
  --name resortslite-cluster \
  --region us-east-1 \
  --nodegroup-name resortslite-nodes \
  --node-type t3.medium \
  --nodes 2 \
  --nodes-max 4
```

### 2. Configure kubectl

```bash
aws eks update-kubeconfig --region us-east-1 --name resortslite-cluster
```

### 3. Deploy the Application

#### Linux / macOS

```bash
./scripts/deploy-image.sh
```

#### Windows

```cmd
scripts\deploy-image.bat
```

The script will prompt for:

1. AWS region
2. EKS cluster name
3. Full image URI (from the build step)
4. Environment variables (DB_HOST, DB_PORT, DB_NAME, DB_USERNAME, DB_PASSWORD, PAYMENT_ENDPOINT, INVENTORY_ENDPOINT, NOTIFICATION_ENDPOINT)

For credentials (DB_USERNAME, DB_PASSWORD), the script creates a Kubernetes Secret
(`resortslite-secrets`) and injects them via `valueFrom.secretKeyRef`.

### 4. Verify Deployment

```bash
kubectl get pods -n resortslite
kubectl get svc -n resortslite
kubectl get ingress -n resortslite
```

---

## Kubernetes Manifests

| File | Description |
|---|---|
| `kubernetes/namespace.yaml` | Namespace `resortslite` |
| `kubernetes/deployment.yaml` | Deployment with 2 replicas, resource limits, liveness/readiness probes |
| `kubernetes/service.yaml` | ClusterIP service on port 80 → 8080 |
| `kubernetes/ingress.yaml` | ALB Ingress with `resortslite.example.com` host |

### Deployment Details

- **Replicas**: 2 (for high availability)
- **Container port**: 8080
- **Health endpoint**: `/actuator/health` (liveness and readiness probes)
- **Resource requests**: CPU 250m, Memory 512Mi
- **Resource limits**: CPU 500m, Memory 1Gi
- **Secrets**: DB credentials stored in Kubernetes Secret `resortslite-secrets`

### Ingress

The ALB Ingress Controller is configured with:

- `kubernetes.io/ingress.class: alb`
- `alb.ingress.kubernetes.io/scheme: internet-facing`
- Health check path: `/actuator/health`

---

## Configuration Management

All configuration is externalised via environment variables. The application reads:

| Environment Variable | Description | Default |
|---|---|---|
| `SERVER_PORT` | Application port | 8080 |
| `DB_HOST` | SQL Server host | localhost |
| `DB_PORT` | SQL Server port | 1433 |
| `DB_NAME` | Database name | ResortsDB |
| `DB_USERNAME` | Database username | — |
| `DB_PASSWORD` | Database password | — |
| `PAYMENT_ENDPOINT` | Payment service URL | http://payment-svc.internal:9090/charge |
| `INVENTORY_ENDPOINT` | Inventory service URL | http://inventory-svc.internal:8081/rooms |
| `NOTIFICATION_ENDPOINT` | Notification service URL | http://notify.internal:7070/send |
| `REPORT_PATH` | Report file directory | /app/reports/ |
| `BACKUP_PATH` | Backup file directory | /app/backups/ |
| `SPRING_PROFILES_ACTIVE` | Spring profile | prod |

Credentials are injected via Kubernetes Secrets and never stored in the
application code or container image.

---

## Security Considerations

- **No hardcoded credentials**: All database credentials and service endpoints
  are externalised via environment variables and Kubernetes Secrets.
- **Non-root container**: The Dockerfile creates and runs as a non-root user.
- **ALB Ingress**: All traffic enters through an AWS Application Load Balancer.
- **Secrets management**: Database credentials are stored in Kubernetes Secrets,
  not in ConfigMaps or source code.
- **Container image scanning**: Images should be scanned for vulnerabilities
  before deployment (e.g. using Amazon ECR image scanning).

---

## Java Notes

### JVM Settings

The container runs with the following JVM options:

```
-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0
```

- `-Xmx512m`: Maximum heap size of 512 MB
- `-Xms256m`: Initial heap size of 256 MB
- `-XX:+UseContainerSupport`: Enables container-aware memory limits
- `-XX:MaxRAMPercentage=75.0`: Uses 75% of the container's memory limit for the heap

These settings are tuned for the EKS deployment's resource limits
(512Mi request, 1Gi limit).

### Spring Profiles

The application runs with `SPRING_PROFILES_ACTIVE=prod` in the container.
The profile is set via the `SPRING_PROFILES_ACTIVE` environment variable.

### Health Endpoints

The Spring Boot Actuator provides a health check endpoint at:

```
GET /actuator/health
```

This endpoint is used by:

- **Liveness probe**: Checks if the application is running
- **Readiness probe**: Checks if the application is ready to receive traffic

The ALB Ingress Controller uses `/actuator/health` as the health check path.

---

## Troubleshooting

### Pod Fails to Start

```bash
kubectl describe pod -n resortslite <pod-name>
kubectl logs -n resortslite <pod-name>
```

Common causes:

- Missing environment variables — check the Secret and ConfigMap
- Database connectivity — verify DB_HOST, DB_PORT, DB_NAME
- Image pull errors — verify the image URI and ECR permissions

### Service Issues

```bash
kubectl get svc -n resortslite
kubectl describe svc resortslite-service -n resortslite
```

### Ingress Problems

```bash
kubectl describe ingress resortslite-ingress -n resortslite
```

Check that the AWS Load Balancer Controller is installed and running.

### Rollback

```bash
kubectl rollout undo deployment/resortslite -n resortslite
```

---

## Scaling and Management

### Horizontal Pod Autoscaler (HPA)

```bash
kubectl autoscale deployment resortslite --cpu-percent=70 --min=2 --max=5 -n resortslite
```

### Manual Scaling

```bash
kubectl scale deployment resortslite --replicas=3 -n resortslite
```

### Rolling Updates

```bash
kubectl set image deployment/resortslite resortslite=<new-image-uri> -n resortslite
kubectl rollout status deployment/resortslite -n resortslite
```
