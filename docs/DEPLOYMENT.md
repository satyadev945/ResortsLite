# ResortsLite — Deployment Guide

## Overview

This guide covers building, containerizing, and deploying the **ResortsLite** Spring Boot application to **AWS EKS (Elastic Kubernetes Service)**.

- **Framework**: Spring Boot 2.7.18
- **Java Version**: Java 8 (Amazon Corretto 8 runtime)
- **Build Tool**: Maven
- **Application Port**: 8080
- **Health Endpoint**: `/actuator/health`
- **External Dependencies**: SQL Server (MSSQL), Redis (Amazon ElastiCache)

---

## Table of Contents

1. [Prerequisites](#prerequisites)
2. [Project Structure](#project-structure)
3. [Local Development with Docker Compose](#local-development-with-docker-compose)
4. [Build and Push Docker Image](#build-and-push-docker-image)
5. [AWS EKS Prerequisites](#aws-eks-prerequisites)
6. [EKS Cluster Setup](#eks-cluster-setup)
7. [Kubernetes Deployment](#kubernetes-deployment)
8. [Configuration Management](#configuration-management)
9. [Scaling and Management](#scaling-and-management)
10. [Troubleshooting](#troubleshooting)
11. [Security Considerations](#security-considerations)
12. [Java-Specific Notes](#java-specific-notes)

---

## Prerequisites

### Local Development Tools
- **Docker** 20.10+ — [Install Docker](https://docs.docker.com/get-docker/)
- **Docker Compose** v2.0+ — included with Docker Desktop
- **Java 8** (Amazon Corretto 8 recommended) — for local builds
- **Maven 3.8+** — for local builds

### AWS Deployment Tools
- **AWS CLI v2** — [Install AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html)
- **kubectl** — [Install kubectl](https://kubernetes.io/docs/tasks/tools/)
- **eksctl** (optional, for cluster creation) — [Install eksctl](https://eksctl.io/introduction/#installation)

### AWS Permissions Required
- `ecr:GetAuthorizationToken`, `ecr:BatchCheckLayerAvailability`, `ecr:PutImage`
- `eks:DescribeCluster`, `eks:ListClusters`
- `iam:PassRole` (for EKS node groups)

---

## Project Structure

```
tst nw java hk/
├── src/
│   └── main/
│       ├── java/com/demo/resortslite/
│       │   ├── ResortsLiteApplication.java   # Main entry point
│       │   ├── BookingController.java         # REST API controller
│       │   ├── BookingService.java            # Business logic
│       │   ├── ReportService.java             # Report generation
│       │   ├── RedisConfig.java               # Redis/ElastiCache config
│       │   └── entity/Doctor.java
│       └── resources/
│           └── application.properties         # Application configuration
├── kubernetes/
│   ├── namespace.yaml                         # Kubernetes namespace
│   ├── deployment.yaml                        # Application deployment
│   ├── service.yaml                           # ClusterIP service
│   └── ingress.yaml                           # ALB ingress
├── scripts/
│   ├── build-push.sh                          # Linux/macOS build & push
│   ├── build-push.bat                         # Windows build & push
│   ├── deploy-image.sh                        # Linux/macOS EKS deploy
│   └── deploy-image.bat                       # Windows EKS deploy
├── Dockerfile                                 # Multi-stage Docker build
├── docker-compose.yml                         # Local development compose
├── .dockerignore                              # Docker build exclusions
└── pom.xml                                    # Maven build descriptor
```

---

## Local Development with Docker Compose

### 1. Create a `.env` file

Create a `.env` file in the project root with your local configuration:

```env
# Database
SPRING_DATASOURCE_URL=jdbc:sqlserver://your-db-host:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true
SPRING_DATASOURCE_USERNAME=admin
SPRING_DATASOURCE_PASSWORD=your-password

# Redis
REDIS_HOST=localhost
REDIS_PORT=6379

# Service endpoints
PAYMENT_API_URL=http://payment-service:9090/payments/charge
APP_PAYMENT_ENDPOINT=http://payment-service:9090/charge
APP_INVENTORY_ENDPOINT=http://inventory-service:8081/rooms
APP_NOTIFICATION_ENDPOINT=http://notification-service:7070/send

# File paths
REPORT_BASE_PATH=/tmp/reports/
BACKUP_PATH=/tmp/backups/
```

### 2. Build and start the application

```bash
# Build and start
docker compose up --build

# Run in background
docker compose up --build -d

# View logs
docker compose logs -f resortslite

# Stop
docker compose down
```

### 3. Verify the application

```bash
# Health check
curl http://localhost:8080/actuator/health

# Test booking endpoint
curl -X POST "http://localhost:8080/api/bookings/create?guestName=John&roomType=STANDARD&checkIn=2024-01-15&checkOut=2024-01-20"
```

---

## Build and Push Docker Image

### Linux / macOS

```bash
# Make script executable
chmod +x scripts/build-push.sh

# Run from project root
./scripts/build-push.sh
```

The script will prompt you to:
1. Enter an image tag (default: `latest`)
2. Select registry type (AWS ECR or Docker Hub)
3. Provide registry credentials

### Windows

```cmd
scripts\build-push.bat
```

### Manual Docker Build

```bash
# Build image
docker build -t resortslite:latest .

# Tag for ECR
docker tag resortslite:latest <AWS_ACCOUNT_ID>.dkr.ecr.<REGION>.amazonaws.com/resortslite:latest

# Push to ECR
aws ecr get-login-password --region <REGION> | docker login --username AWS --password-stdin <AWS_ACCOUNT_ID>.dkr.ecr.<REGION>.amazonaws.com
docker push <AWS_ACCOUNT_ID>.dkr.ecr.<REGION>.amazonaws.com/resortslite:latest
```

---

## AWS EKS Prerequisites

### 1. Configure AWS CLI

```bash
aws configure
# Enter: AWS Access Key ID, Secret Access Key, Region, Output format
```

### 2. Verify AWS identity

```bash
aws sts get-caller-identity
```

### 3. Install AWS Load Balancer Controller (required for ALB Ingress)

The ingress manifest uses the AWS Load Balancer Controller. Install it on your EKS cluster:

```bash
# Add Helm repo
helm repo add eks https://aws.github.io/eks-charts
helm repo update

# Install controller (replace <CLUSTER_NAME> and <AWS_ACCOUNT_ID>)
helm install aws-load-balancer-controller eks/aws-load-balancer-controller \
  -n kube-system \
  --set clusterName=<CLUSTER_NAME> \
  --set serviceAccount.create=false \
  --set serviceAccount.name=aws-load-balancer-controller
```

---

## EKS Cluster Setup

### Create a new EKS cluster (if needed)

```bash
eksctl create cluster \
  --name resortslite-cluster \
  --region us-east-1 \
  --nodegroup-name standard-workers \
  --node-type t3.medium \
  --nodes 2 \
  --nodes-min 1 \
  --nodes-max 4 \
  --managed
```

### Configure kubectl

```bash
aws eks update-kubeconfig --region <REGION> --name <CLUSTER_NAME>

# Verify connection
kubectl cluster-info
kubectl get nodes
```

---

## Kubernetes Deployment

### Automated Deployment (Recommended)

#### Linux / macOS

```bash
chmod +x scripts/deploy-image.sh
./scripts/deploy-image.sh
```

#### Windows

```cmd
scripts\deploy-image.bat
```

The script will:
1. Prompt for AWS region, EKS cluster name, and image URI
2. Prompt for all required environment variables
3. Configure kubectl
4. Apply all Kubernetes manifests in order
5. Wait for deployment rollout
6. Display the application URL

### Manual Deployment

```bash
# 1. Apply namespace
kubectl apply -f kubernetes/namespace.yaml

# 2. Update deployment.yaml with your image URI
# Replace {{IMAGE_URI}} and all {{PLACEHOLDER}} values

# 3. Apply deployment
kubectl apply -f kubernetes/deployment.yaml

# 4. Apply service
kubectl apply -f kubernetes/service.yaml

# 5. Apply ingress
kubectl apply -f kubernetes/ingress.yaml

# 6. Wait for rollout
kubectl rollout status deployment/resortslite -n resortslite

# 7. Verify
kubectl get pods,svc,ingress -n resortslite
```

### Kubernetes Manifest Descriptions

| File | Description |
|------|-------------|
| `namespace.yaml` | Creates the `resortslite` namespace |
| `deployment.yaml` | Deploys 2 replicas with liveness/readiness probes on `/actuator/health` |
| `service.yaml` | ClusterIP service exposing port 80 → container port 8080 |
| `ingress.yaml` | AWS ALB Ingress with internet-facing scheme and HTTPS redirect |

---

## Configuration Management

### Environment Variables Reference

| Variable | Description | Default |
|----------|-------------|---------|
| `SPRING_DATASOURCE_URL` | SQL Server JDBC URL | `jdbc:sqlserver://localhost:1433;...` |
| `SPRING_DATASOURCE_USERNAME` | Database username | `admin` |
| `SPRING_DATASOURCE_PASSWORD` | Database password | — |
| `REDIS_HOST` | Redis/ElastiCache primary endpoint | `localhost` |
| `REDIS_PORT` | Redis port | `6379` |
| `PAYMENT_API_URL` | Payment service URL | `http://payment-service:9090/...` |
| `APP_PAYMENT_ENDPOINT` | Payment charge endpoint | `http://payment-service:9090/charge` |
| `APP_INVENTORY_ENDPOINT` | Inventory service endpoint | `http://inventory-service:8081/rooms` |
| `APP_NOTIFICATION_ENDPOINT` | Notification service endpoint | `http://notification-service:7070/send` |
| `REPORT_BASE_PATH` | Report file base path | `/tmp/reports/` |
| `BACKUP_PATH` | Backup file path | `/tmp/backups/` |
| `SPRING_PROFILES_ACTIVE` | Spring profile | `docker` |
| `JAVA_OPTS` | JVM options | `-Xms256m -Xmx512m ...` |
| `TZ` | Timezone | `UTC` |

### Using Kubernetes Secrets for Sensitive Values

For production, store sensitive values in Kubernetes Secrets:

```bash
kubectl create secret generic resortslite-secrets \
  --from-literal=SPRING_DATASOURCE_PASSWORD='your-password' \
  --from-literal=SPRING_DATASOURCE_USERNAME='admin' \
  -n resortslite
```

Reference in `deployment.yaml`:

```yaml
env:
  - name: SPRING_DATASOURCE_PASSWORD
    valueFrom:
      secretKeyRef:
        name: resortslite-secrets
        key: SPRING_DATASOURCE_PASSWORD
```

### Using AWS Secrets Manager (Recommended for Production)

```bash
# Store secret
aws secretsmanager create-secret \
  --name resortslite/db-credentials \
  --secret-string '{"username":"admin","password":"your-password"}'

# Use External Secrets Operator to sync to Kubernetes Secrets
```

---

## Scaling and Management

### Manual Scaling

```bash
# Scale to 3 replicas
kubectl scale deployment resortslite --replicas=3 -n resortslite
```

### Horizontal Pod Autoscaler (HPA)

```bash
kubectl autoscale deployment resortslite \
  --cpu-percent=70 \
  --min=2 \
  --max=10 \
  -n resortslite

# Check HPA status
kubectl get hpa -n resortslite
```

### Rolling Updates

```bash
# Update image
kubectl set image deployment/resortslite \
  resortslite=<NEW_IMAGE_URI> \
  -n resortslite

# Monitor rollout
kubectl rollout status deployment/resortslite -n resortslite
```

### Rollback

```bash
# Rollback to previous version
kubectl rollout undo deployment/resortslite -n resortslite

# Rollback to specific revision
kubectl rollout history deployment/resortslite -n resortslite
kubectl rollout undo deployment/resortslite --to-revision=2 -n resortslite
```

---

## Troubleshooting

### Pod Not Starting

```bash
# Check pod status
kubectl get pods -n resortslite

# Describe pod for events
kubectl describe pod <POD_NAME> -n resortslite

# View pod logs
kubectl logs <POD_NAME> -n resortslite

# View previous container logs (if crashed)
kubectl logs <POD_NAME> -n resortslite --previous
```

### Common Issues

#### 1. OOMKilled (Out of Memory)
```bash
# Check resource usage
kubectl top pods -n resortslite

# Increase memory limits in deployment.yaml
# resources.limits.memory: "2Gi"
```

#### 2. CrashLoopBackOff
```bash
# Check logs for startup errors
kubectl logs <POD_NAME> -n resortslite --previous

# Common causes:
# - Cannot connect to SQL Server (check SPRING_DATASOURCE_URL)
# - Cannot connect to Redis (check REDIS_HOST, REDIS_PORT)
# - Missing environment variables
```

#### 3. Readiness Probe Failing
```bash
# JVM startup can be slow — increase initialDelaySeconds in deployment.yaml
# readinessProbe.initialDelaySeconds: 60

# Check if actuator endpoint is accessible
kubectl exec -it <POD_NAME> -n resortslite -- wget -qO- http://localhost:8080/actuator/health
```

#### 4. Ingress Not Getting External IP
```bash
# Check AWS Load Balancer Controller is installed
kubectl get pods -n kube-system | grep aws-load-balancer

# Check ingress events
kubectl describe ingress resortslite-ingress -n resortslite
```

#### 5. Redis Connection Refused
```bash
# Verify ElastiCache endpoint is correct
kubectl exec -it <POD_NAME> -n resortslite -- env | grep REDIS

# Check security groups allow EKS nodes to reach ElastiCache
```

#### 6. SQL Server Connection Timeout
```bash
# Verify datasource URL
kubectl exec -it <POD_NAME> -n resortslite -- env | grep SPRING_DATASOURCE

# Check VPC security groups and subnet routing
```

### Useful kubectl Commands

```bash
# Get all resources in namespace
kubectl get all -n resortslite

# Watch pod status
kubectl get pods -n resortslite -w

# Execute shell in running pod
kubectl exec -it <POD_NAME> -n resortslite -- /bin/sh

# Port-forward for local testing
kubectl port-forward svc/resortslite-service 8080:80 -n resortslite

# View deployment events
kubectl describe deployment resortslite -n resortslite
```

---

## Security Considerations

1. **Never hardcode credentials** — Use Kubernetes Secrets or AWS Secrets Manager
2. **Use IRSA** (IAM Roles for Service Accounts) for AWS service access from pods
3. **Enable network policies** to restrict pod-to-pod communication
4. **Use private ECR repositories** with image scanning enabled
5. **Run as non-root** — The Dockerfile creates and uses a non-root `appuser`
6. **Enable Pod Security Standards** — Apply `restricted` or `baseline` policies
7. **Rotate secrets regularly** — Use AWS Secrets Manager rotation
8. **Enable EKS audit logging** — For compliance and security monitoring
9. **Use TLS** — The ingress is configured with HTTPS redirect (port 443)
10. **Scan images** — Enable ECR image scanning on push

---

## Java-Specific Notes

### JVM Memory Configuration

The application is configured with container-aware JVM settings:

```
-Xms256m                    # Initial heap size
-Xmx512m                    # Maximum heap size
-XX:+UseContainerSupport    # Enable container memory awareness
-XX:MaxRAMPercentage=75.0   # Use 75% of container memory for heap
-XX:+ExitOnOutOfMemoryError # Exit cleanly on OOM
```

Adjust these in the `JAVA_OPTS` environment variable based on your workload.

### Spring Boot Actuator

The application exposes `/actuator/health` for health monitoring. This endpoint is used by:
- Kubernetes liveness probe (checks if app is alive)
- Kubernetes readiness probe (checks if app can serve traffic)
- AWS ALB health checks (via ingress annotation)

### Spring Session with Redis

Sessions are stored in Amazon ElastiCache (Redis) via Spring Session. This enables:
- Session persistence across pod restarts
- Session sharing across all pod replicas
- Horizontal scaling without sticky sessions

Ensure `REDIS_HOST` points to your ElastiCache primary endpoint.

### Startup Time

Java 8 Spring Boot applications typically take 30–60 seconds to start. The Kubernetes probes are configured with:
- `initialDelaySeconds: 60` for liveness probe
- `initialDelaySeconds: 30` for readiness probe

Adjust these values if your application takes longer to start.

### Logging

Logs are written to stdout/stderr and captured by Kubernetes. To view:

```bash
kubectl logs -f <POD_NAME> -n resortslite
```

For centralized logging, consider integrating with:
- **AWS CloudWatch Logs** via Fluent Bit DaemonSet
- **Amazon OpenSearch** for log analytics

---

*Generated for ResortsLite — Spring Boot 2.7.18 / Java 8 / AWS EKS*
