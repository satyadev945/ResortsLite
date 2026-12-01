# ResortsLite — Deployment Guide

## Table of Contents
1. [Overview](#overview)
2. [Prerequisites](#prerequisites)
3. [Project Analysis](#project-analysis)
4. [Local Development with Docker Compose](#local-development-with-docker-compose)
5. [Build and Push Docker Image](#build-and-push-docker-image)
6. [AWS EKS Deployment](#aws-eks-deployment)
7. [Kubernetes Manifest Reference](#kubernetes-manifest-reference)
8. [Configuration Management](#configuration-management)
9. [Scaling and Management](#scaling-and-management)
10. [Troubleshooting](#troubleshooting)
11. [Security Considerations](#security-considerations)

---

## Overview

**Application**: ResortsLite  
**Framework**: Spring Boot 2.7.x  
**Java Version**: 8  
**Build Tool**: Maven  
**Package Type**: JAR (executable fat JAR via spring-boot-maven-plugin)  
**Application Port**: 8080  
**Health Endpoint**: `/actuator/health`  
**Target Platform**: AWS EKS (Elastic Kubernetes Service)

ResortsLite is a legacy resort booking REST API that has been containerised for deployment on AWS EKS. It uses:
- **SQL Server** (Azure/AWS RDS) for persistent booking data
- **Amazon ElastiCache (Redis)** for distributed HTTP session storage and booking cache
- **Spring Boot Actuator** for health and readiness probes

---

## Prerequisites

### Local Development
| Tool | Version | Purpose |
|------|---------|---------|
| Docker | 20.10+ | Build and run containers |
| Docker Compose | 2.x | Local multi-service orchestration |
| Java 8 JDK | 8u292+ | Local builds (optional) |
| Maven | 3.8+ | Local builds (optional) |

### AWS EKS Deployment
| Tool | Version | Purpose |
|------|---------|---------|
| AWS CLI | 2.x | AWS authentication and ECR operations |
| kubectl | 1.27+ | Kubernetes cluster management |
| eksctl | 0.150+ | EKS cluster creation (optional) |
| Docker | 20.10+ | Image build and push |

### AWS IAM Permissions Required
```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "ecr:GetAuthorizationToken",
        "ecr:BatchCheckLayerAvailability",
        "ecr:GetDownloadUrlForLayer",
        "ecr:BatchGetImage",
        "ecr:PutImage",
        "ecr:InitiateLayerUpload",
        "ecr:UploadLayerPart",
        "ecr:CompleteLayerUpload",
        "ecr:CreateRepository",
        "ecr:DescribeRepositories",
        "eks:DescribeCluster",
        "eks:ListClusters"
      ],
      "Resource": "*"
    }
  ]
}
```

---

## Project Analysis

| Property | Value |
|----------|-------|
| Artifact ID | resortsLite |
| Group ID | com.demo |
| Spring Boot | 2.7.18 |
| Java | 8 |
| Builder Image | maven:3.8.6-openjdk-8-slim |
| Runtime Image | eclipse-temurin:8-jre (explicit override applied) |
| Application Port | 8080 |
| Management Port | 8080 (same, via `/actuator`) |
| Health Endpoint | `/actuator/health` |
| Session Store | Amazon ElastiCache (Redis) via Spring Session |
| Database | SQL Server (MSSQL) |

---

## Local Development with Docker Compose

### 1. Configure Environment Variables

Create a `.env` file in the project root (never commit this file):

```bash
# Redis / ElastiCache
REDIS_HOST=localhost
REDIS_PORT=6379
REDIS_PASSWORD=
REDIS_SSL=false

# SQL Server
SPRING_DATASOURCE_URL=jdbc:sqlserver://localhost:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true
SPRING_DATASOURCE_USERNAME=admin
SPRING_DATASOURCE_PASSWORD=your-password-here

# Internal service endpoints
PAYMENT_API_URL=http://payment-service:9090/payments/charge
APP_PAYMENT_ENDPOINT=http://payment-svc.internal:9090/charge
APP_INVENTORY_ENDPOINT=http://inventory-svc.internal:8081/rooms
APP_NOTIFICATION_ENDPOINT=http://notify.internal:7070/send

# File paths
REPORT_BASE_PATH=/var/legacy/reports
BACKUP_PATH=/backups/nightly
```

### 2. Build and Start the Application

```bash
# Build the image and start the container
docker-compose up --build

# Run in detached mode
docker-compose up --build -d

# View logs
docker-compose logs -f resortslite

# Stop the application
docker-compose down
```

### 3. Verify the Application

```bash
# Health check
curl http://localhost:8080/actuator/health

# Test booking endpoint
curl -X POST "http://localhost:8080/api/bookings/create?guestName=John&roomType=SUITE&checkIn=2024-06-01&checkOut=2024-06-05"
```

---

## Build and Push Docker Image

### Linux / macOS

```bash
# Make the script executable
chmod +x scripts/build-push.sh

# Run from project root
./scripts/build-push.sh
```

The script will prompt you to:
1. Enter an image tag (default: `latest`)
2. Select registry type: **1) AWS ECR** or **2) Docker Hub**
3. Provide registry credentials and details

**AWS ECR Example:**
```
Enter image tag [latest]: v1.0.0
Select container registry:
  1) AWS ECR
  2) Docker Hub
Enter choice [1 or 2]: 1
Enter AWS Region (e.g. us-east-1): us-east-1
Enter AWS Account ID: 123456789012
Enter ECR repository name [resortslite]: resortslite
```

### Windows

```cmd
scripts\build-push.bat
```

---

## AWS EKS Deployment

### Step 1: Create or Connect to EKS Cluster

```bash
# Create a new EKS cluster (if needed)
eksctl create cluster \
  --name resortslite-cluster \
  --region us-east-1 \
  --nodegroup-name standard-workers \
  --node-type t3.medium \
  --nodes 2 \
  --nodes-min 1 \
  --nodes-max 4

# Or connect to an existing cluster
aws eks update-kubeconfig --region us-east-1 --name your-cluster-name
```

### Step 2: Install AWS Load Balancer Controller

The Ingress manifest uses the AWS Load Balancer Controller (ALB Ingress Controller):

```bash
# Add the EKS chart repository
helm repo add eks https://aws.github.io/eks-charts
helm repo update

# Install the controller
helm install aws-load-balancer-controller eks/aws-load-balancer-controller \
  -n kube-system \
  --set clusterName=resortslite-cluster \
  --set serviceAccount.create=false \
  --set serviceAccount.name=aws-load-balancer-controller
```

### Step 3: Create Kubernetes Secrets

Before deploying, create the required secrets:

```bash
kubectl create namespace resortslite

kubectl create secret generic resortslite-secrets \
  --namespace resortslite \
  --from-literal=db-username='your-db-username' \
  --from-literal=db-password='your-db-password' \
  --from-literal=redis-password='your-redis-password'
```

### Step 4: Run the Deployment Script

**Linux / macOS:**
```bash
chmod +x scripts/deploy-image.sh
./scripts/deploy-image.sh
```

**Windows:**
```cmd
scripts\deploy-image.bat
```

The script will prompt for:
- AWS Region
- EKS Cluster Name
- Full Docker image URI (e.g., `123456789012.dkr.ecr.us-east-1.amazonaws.com/resortslite:v1.0.0`)
- Environment variable values (Redis host, DB URL, service endpoints, etc.)

### Step 5: Verify Deployment

```bash
# Check all resources in the namespace
kubectl get all -n resortslite

# Check pod logs
kubectl logs -l app=resortslite -n resortslite --tail=100

# Check ingress and get ALB URL
kubectl get ingress -n resortslite

# Test health endpoint via ALB
curl http://<ALB_DNS_NAME>/actuator/health
```

---

## Kubernetes Manifest Reference

### namespace.yaml
Creates the `resortslite` namespace to isolate all application resources.

### deployment.yaml
- **Replicas**: 2 (for high availability)
- **Image**: Pulled from `{{IMAGE_URI}}` (replaced at deploy time)
- **Resources**: 250m CPU / 512Mi memory (requests); 500m CPU / 1Gi memory (limits)
- **Liveness Probe**: `GET /actuator/health` — starts after 60s, checks every 30s
- **Readiness Probe**: `GET /actuator/health` — starts after 30s, checks every 15s
- **Volumes**: `emptyDir` for `/var/legacy/reports` and `/backups/nightly`

### service.yaml
- **Type**: ClusterIP (internal only)
- **Port**: 80 → 8080 (container port)

### ingress.yaml
- **Class**: AWS ALB (internet-facing)
- **Health Check Path**: `/actuator/health`
- **Host**: `resortslite.example.com` (update to your actual domain)

To use a custom domain, update `kubernetes/ingress.yaml`:
```yaml
spec:
  rules:
    - host: your-actual-domain.com
```

---

## Configuration Management

### Environment Variables Reference

| Variable | Description | Default |
|----------|-------------|---------|
| `REDIS_HOST` | ElastiCache primary endpoint | `localhost` |
| `REDIS_PORT` | Redis port | `6379` |
| `REDIS_PASSWORD` | Redis auth token | *(empty)* |
| `REDIS_SSL` | Enable TLS for Redis | `false` |
| `SPRING_DATASOURCE_URL` | SQL Server JDBC URL | *(hardcoded fallback)* |
| `SPRING_DATASOURCE_USERNAME` | DB username | `admin` |
| `SPRING_DATASOURCE_PASSWORD` | DB password | *(none)* |
| `PAYMENT_API_URL` | Payment service URL | `http://payment-service:9090/payments/charge` |
| `APP_PAYMENT_ENDPOINT` | Payment charge endpoint | `http://payment-svc.internal:9090/charge` |
| `APP_INVENTORY_ENDPOINT` | Inventory service URL | `http://inventory-svc.internal:8081/rooms` |
| `APP_NOTIFICATION_ENDPOINT` | Notification service URL | `http://notify.internal:7070/send` |
| `REPORT_BASE_PATH` | Report file directory | `/var/legacy/reports` |
| `BACKUP_PATH` | Backup directory | `/backups/nightly` |
| `SPRING_PROFILES_ACTIVE` | Spring profile | `docker` |
| `JAVA_OPTS` | JVM options | `-XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Xms256m -Xmx512m` |
| `TZ` | Timezone | `UTC` |

### Using AWS Secrets Manager

For production, store sensitive values in AWS Secrets Manager and inject via the AWS Secrets and Configuration Provider (ASCP):

```bash
# Store DB credentials
aws secretsmanager create-secret \
  --name resortslite/db-credentials \
  --secret-string '{"username":"admin","password":"your-password"}'

# Store Redis auth token
aws secretsmanager create-secret \
  --name resortslite/redis-auth \
  --secret-string '{"password":"your-redis-token"}'
```

---

## Scaling and Management

### Horizontal Pod Autoscaler (HPA)

```bash
# Create HPA based on CPU utilization
kubectl autoscale deployment resortslite \
  --namespace resortslite \
  --cpu-percent=70 \
  --min=2 \
  --max=10

# Check HPA status
kubectl get hpa -n resortslite
```

### Rolling Updates

```bash
# Update the image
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

# Rollback to a specific revision
kubectl rollout history deployment/resortslite -n resortslite
kubectl rollout undo deployment/resortslite --to-revision=2 -n resortslite
```

### Manual Scaling

```bash
# Scale to 4 replicas
kubectl scale deployment resortslite --replicas=4 -n resortslite
```

---

## Troubleshooting

### Pod Not Starting

```bash
# Check pod status
kubectl get pods -n resortslite

# Describe pod for events
kubectl describe pod <pod-name> -n resortslite

# Check container logs
kubectl logs <pod-name> -n resortslite

# Check previous container logs (if crashed)
kubectl logs <pod-name> -n resortslite --previous
```

### Common Issues

**1. CrashLoopBackOff — Redis connection failure**
```
Caused by: org.springframework.data.redis.RedisConnectionFailureException
```
- Verify `REDIS_HOST` environment variable is set correctly
- Ensure ElastiCache security group allows inbound on port 6379 from EKS node group
- Check `REDIS_SSL` matches ElastiCache in-transit encryption setting

**2. CrashLoopBackOff — SQL Server connection failure**
```
com.microsoft.sqlserver.jdbc.SQLServerException: Cannot open server
```
- Verify `SPRING_DATASOURCE_URL` is correct
- Ensure RDS/SQL Server security group allows inbound on port 1433 from EKS node group
- Confirm `SPRING_DATASOURCE_USERNAME` and `SPRING_DATASOURCE_PASSWORD` secrets are created

**3. Liveness probe failing**
```
Liveness probe failed: HTTP probe failed with statuscode: 503
```
- JVM startup can take 30–60 seconds; increase `initialDelaySeconds` if needed
- Check application logs for startup errors
- Verify `management.endpoints.web.exposure.include=health` in application.properties

**4. Ingress not getting ALB address**
```
kubectl get ingress -n resortslite
# ADDRESS column is empty
```
- Verify AWS Load Balancer Controller is installed and running
- Check controller logs: `kubectl logs -n kube-system -l app.kubernetes.io/name=aws-load-balancer-controller`
- Ensure EKS node IAM role has `elasticloadbalancing:*` permissions

**5. ImagePullBackOff**
```
Failed to pull image: no basic auth credentials
```
- Verify ECR repository exists in the correct region
- Ensure EKS node IAM role has `ecr:GetAuthorizationToken` and `ecr:BatchGetImage` permissions
- Check image URI format: `<account>.dkr.ecr.<region>.amazonaws.com/<repo>:<tag>`

### Useful Diagnostic Commands

```bash
# Get all resources in namespace
kubectl get all -n resortslite

# Watch pod status in real time
kubectl get pods -n resortslite -w

# Execute shell in running pod
kubectl exec -it <pod-name> -n resortslite -- /bin/sh

# Port-forward for local testing
kubectl port-forward svc/resortslite-service 8080:80 -n resortslite

# Check resource usage
kubectl top pods -n resortslite
```

---

## Security Considerations

1. **Never commit secrets**: Use Kubernetes Secrets, AWS Secrets Manager, or AWS Parameter Store for all credentials.

2. **Non-root container**: The Dockerfile creates and uses a non-root `appuser` to reduce attack surface.

3. **Database credentials**: The hardcoded credentials in `application.properties` and `BookingService.java` must be replaced with environment variable references before production deployment. Use the Kubernetes Secret `resortslite-secrets` created in Step 3.

4. **SQL Injection**: The application contains SQL injection vulnerabilities (string concatenation in `BookingService`). These should be remediated by using parameterised queries before production use.

5. **Dependency vulnerabilities**: The `pom.xml` includes `log4j-core:2.14.1` (CVE-2021-44228 Log4Shell) and `commons-collections:3.2.1` (CVE-2015-6420). Upgrade these before production deployment:
   - `log4j-core` → 2.17.2+
   - `commons-collections` → 3.2.2+

6. **HTTPS**: Configure TLS termination at the ALB level. Add the following annotation to `ingress.yaml`:
   ```yaml
   alb.ingress.kubernetes.io/listen-ports: '[{"HTTPS": 443}]'
   alb.ingress.kubernetes.io/certificate-arn: arn:aws:acm:us-east-1:ACCOUNT:certificate/CERT-ID
   ```

7. **Network Policies**: Consider adding Kubernetes NetworkPolicy resources to restrict pod-to-pod communication.

8. **Image scanning**: Enable ECR image scanning to detect vulnerabilities in the container image:
   ```bash
   aws ecr put-image-scanning-configuration \
     --repository-name resortslite \
     --image-scanning-configuration scanOnPush=true \
     --region us-east-1
   ```

---

## Java-Specific Notes

### JVM Memory Configuration
The container is configured with:
- `-XX:+UseContainerSupport`: Enables JVM container awareness (reads cgroup limits)
- `-XX:MaxRAMPercentage=75.0`: Uses 75% of container memory limit for heap
- `-Xms256m -Xmx512m`: Explicit heap bounds as a safety net
- Container memory limit: 1Gi → effective max heap ≈ 768Mi

### Spring Boot Actuator
Health endpoints are exposed at:
- `GET /actuator/health` — liveness and readiness probe target
- Management endpoints are restricted to `health` only (see `application.properties`)

### Spring Session with Redis
Session data is stored in Amazon ElastiCache (Redis) via Spring Session. This enables:
- Horizontal scaling without sticky sessions
- Session persistence across container restarts
- Shared session state across all EKS pods

### Graceful Shutdown
The container uses `exec java ...` in the ENTRYPOINT to ensure SIGTERM is forwarded directly to the JVM, enabling Spring Boot's graceful shutdown mechanism.
