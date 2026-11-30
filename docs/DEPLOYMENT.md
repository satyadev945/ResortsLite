# ResortsLite — AWS EKS Deployment Guide

## Prerequisites and System Requirements

### System Requirements
- **Java**: 8 (JDK 8)
- **Build Tool**: Maven 3.6+
- **Docker**: 20.10+ for building container images
- **AWS CLI**: 2.x for ECR authentication and EKS cluster configuration
- **kubectl**: v1.21+ (matching your EKS cluster version)
- **eksctl**: Optional, for EKS cluster creation

### AWS Prerequisites
- An AWS account with permissions to:
  - Create and manage ECR repositories
  - Create and manage EKS clusters
  - Create Kubernetes Secrets
- An ECR registry URL (account ID + region, e.g., `123456789012.dkr.ecr.us-east-1.amazonaws.com`)
- An existing EKS cluster (or use eksctl to create one)

### External Services
The application requires the following external services (provided separately, not deployed via these manifests):
- **Database**: SQL Server reachable via `DB_URL`, `DB_USER`, `DB_PASSWORD`
- **Redis**: ElastiCache for Redis for session storage and caching (`REDIS_HOST`, `REDIS_PORT`, `REDIS_PASSWORD`)
- **Payment API**: External payment service (`PAYMENT_API` / `PAYMENT_ENDPOINT`)
- **Inventory API**: External inventory service (`INVENTORY_ENDPOINT`)
- **Notification API**: External notification service (`NOTIFICATION_ENDPOINT`)

## Local Setup with Docker Compose

1. Ensure Docker is running.
2. Create a `.env` file in the project root with your credentials:
   ```
   DB_URL=jdbc:sqlserver://your-db-host:1433;databaseName=ResortsDB
   DB_USER=your_db_user
   DB_PASSWORD=your_db_password
   REDIS_HOST=localhost
   REDIS_PORT=6379
   REDIS_PASSWORD=your_redis_password
   ```
3. Build and start the application:
   ```bash
   docker-compose up --build
   ```
4. The application will be available at `http://localhost:8080`.
5. Health check endpoint: `http://localhost:8080/actuator/health`

## Building and Pushing the Container Image

### Using build-push.sh (Linux/macOS)
```bash
chmod +x scripts/build-push.sh
./scripts/build-push.sh
```
The script will prompt for:
- AWS region
- ECR registry URL
- ECR repository name
- Image tag (or press Enter for `latest`)

It will:
1. Authenticate with AWS ECR
2. Create the repository if it doesn't exist
3. Build the Docker image
4. Push the image to ECR

### Using build-push.bat (Windows)
```cmd
scripts\build-push.bat
```
Follow the same prompts as above.

## AWS EKS Deployment

### EKS Cluster Setup
If you don't have an existing EKS cluster, create one:
```bash
eksctl create cluster --name resorts-lite-cluster --region us-east-1 --nodegroup-name resorts-lite-nodes --node-type t3.medium --nodes 2
```

### Deploying the Application

1. Run the deploy script:
   ```bash
   chmod +x scripts/deploy-image.sh
   ./scripts/deploy-image.sh
   ```
   The script will prompt for:
   - AWS region
   - EKS cluster name
   - Full image URI (from the build-push step)
   - Environment variable values for non-credential config
   - Credential values (DB_USER, DB_PASSWORD, REDIS_PASSWORD) — entered silently

2. The script will:
   - Configure kubectl for your EKS cluster
   - Create the namespace
   - Create a Kubernetes Secret for credentials
   - Replace placeholders in deployment.yaml
   - Apply namespace, deployment, service, and ingress manifests
   - Wait for the rollout to complete
   - Show deployment status and application URL

### Manual Deployment (Alternative)

If you prefer to deploy manually:

```bash
# Configure kubectl
aws eks update-kubeconfig --region us-east-1 --name resorts-lite-cluster

# Create namespace
kubectl apply -f kubernetes/namespace.yaml

# Create secrets (replace values with your actual credentials)
kubectl create secret generic resorts-lite-secrets -n resorts-lite \
  --from-literal=db-user="your_db_user" \
  --from-literal=db-password="your_db_password" \
  --from-literal=redis-password="your_redis_password"

# Replace placeholders in deployment.yaml
sed -i 's|{{IMAGE_URI}}|your-ecr-url/resorts-lite:latest|g' kubernetes/deployment.yaml
sed -i 's|{{DB_URL}}|jdbc:sqlserver://your-db:1433;databaseName=ResortsDB|g' kubernetes/deployment.yaml
# ... (replace other placeholders as needed)

# Apply manifests
kubectl apply -f kubernetes/deployment.yaml
kubectl apply -f kubernetes/service.yaml
kubectl apply -f kubernetes/ingress.yaml

# Wait for rollout
kubectl rollout status deployment/resorts-lite -n resorts-lite
```

### Manifest Descriptions

- **kubernetes/namespace.yaml**: Creates the `resorts-lite` namespace for all resources.
- **kubernetes/deployment.yaml**: Defines a Deployment with 2 replicas, the container image, environment variables (from ConfigMap/Secret), resource limits, and liveness/readiness probes.
- **kubernetes/service.yaml**: Creates a ClusterIP Service routing traffic on port 80 to the container port 8080.
- **kubernetes/ingress.yaml**: Creates an ALB Ingress with the AWS Load Balancer Controller annotations, routing `resorts-lite.example.com` to the service.

### Accessing the Application

After deployment, find the ingress URL:
```bash
kubectl get ingress resorts-lite-ingress -n resorts-lite
```

The application will be accessible at `https://resorts-lite.example.com`.

### Health Check Endpoint

The application exposes a health check endpoint at `/actuator/health` via Spring Boot Actuator:
- **Liveness probe**: `/actuator/health/liveness`
- **Readiness probe**: `/actuator/health/readiness`

These are used by the Kubernetes probes configured in the deployment manifest.

## Configuration Management

All configuration is externalized via environment variables:

| Variable | Description | Default |
|---|---|---|
| `APP_PORT` | Application port | `8080` |
| `SPRING_PROFILES_ACTIVE` | Spring profile | `prod` |
| `DB_URL` | Database JDBC URL | `jdbc:sqlserver://localhost:1433;databaseName=ResortsDB` |
| `DB_USER` | Database username | *(empty — from Secret)* |
| `DB_PASSWORD` | Database password | *(empty — from Secret)* |
| `REDIS_HOST` | Redis host | `localhost` |
| `REDIS_PORT` | Redis port | `6379` |
| `REDIS_PASSWORD` | Redis password | *(empty — from Secret)* |
| `REDIS_SSL` | Enable Redis TLS | `false` |
| `PAYMENT_API` | Payment API URL | `https://payment-svc.default.svc.cluster.local/payments/charge` |
| `PAYMENT_ENDPOINT` | Payment endpoint | `https://payment-svc.default.svc.cluster.local/payments/charge` |
| `INVENTORY_ENDPOINT` | Inventory service URL | `https://inventory-svc.default.svc.cluster.local/rooms` |
| `NOTIFICATION_ENDPOINT` | Notification service URL | `https://notify-svc.default.svc.cluster.local/send` |
| `REPORT_PATH` | Report file directory | `/app/reports` |
| `BACKUP_PATH` | Backup file directory | `/app/backups` |

### Credentials

All credentials are stored in a Kubernetes Secret named `resorts-lite-secrets` and injected as environment variables:
- `DB_USER` → `db-user` key
- `DB_PASSWORD` → `db-password` key
- `REDIS_PASSWORD` → `redis-password` key

## Security Considerations and Best Practices

1. **Secrets Management**: All credentials (DB_USER, DB_PASSWORD, REDIS_PASSWORD) are stored in Kubernetes Secrets, never in the container image or source code.
2. **Non-root User**: The container runs as a non-root user (`appuser`) for security.
3. **HTTPS**: All service endpoints use HTTPS URLs by default.
4. **TLS for Redis**: Set `REDIS_SSL=true` when connecting to ElastiCache with in-transit encryption.
5. **Resource Limits**: The container has CPU and memory limits to prevent resource exhaustion.
6. **Health Probes**: Liveness and readiness probes ensure traffic is only routed to healthy pods.
7. **Image Scanning**: Scan the container image for vulnerabilities before pushing to ECR.
8. **IAM Roles**: Use IRSA (IAM Roles for Service Accounts) for pods that need AWS API access.

## Java Notes

### JVM Settings
The container is configured with the following JVM settings via the `JAVA_OPTS` environment variable:
- `-Xmx512m` — Maximum heap size of 512 MB
- `-Xms256m` — Initial heap size of 256 MB
- `-XX:+UseContainerSupport` — Enables container-aware memory management (Java 8u252+)
- `-XX:MaxRAMPercentage=75.0` — Uses 75% of available container memory for the heap

These settings align with the container's resource limits (512Mi request, 1Gi limit) to ensure the JVM respects cgroup memory limits and avoids OOM kills.

### Spring Profiles
The application uses the `prod` Spring profile by default (`SPRING_PROFILES_ACTIVE=prod`). This profile is appropriate for production deployment on EKS.

### Actuator and Health Endpoints
Spring Boot Actuator is enabled with the following endpoints exposed:
- `/actuator/health` — Overall health check
- `/actuator/health/liveness` — Liveness probe for Kubernetes
- `/actuator/health/readiness` — Readiness probe for Kubernetes
- `/actuator/info` — Application info

The Kubernetes deployment uses `/actuator/health/liveness` and `/actuator/health/readiness` for the liveness and readiness probes respectively.

### Externalized Sessions and Cache
The application uses Spring Session with Redis for distributed session storage, and Spring Cache with Redis for distributed caching. Both are configured via environment variables (`REDIS_HOST`, `REDIS_PORT`, `REDIS_PASSWORD`). This ensures sessions and cache data persist across pod restarts and are shared across all pod replicas.

## Troubleshooting

### Pod Failures
```bash
# Check pod status
kubectl get pods -n resorts-lite

# View pod logs
kubectl logs -f deployment/resorts-lite -n resorts-lite

# Describe pod for events
kubectl describe pod <pod-name> -n resorts-lite
```

### Service Issues
```bash
# Check service
kubectl get svc -n resorts-lite

# Test connectivity from within the cluster
kubectl run debug --image=curlimages/curl -it --rm -- sh
# Then: curl http://resorts-lite-service:80/actuator/health
```

### Ingress Problems
```bash
# Check ingress status
kubectl get ingress -n resorts-lite

# Check ALB controller logs
kubectl logs -n kube-system -l app.kubernetes.io/name=aws-load-balancer-controller
```

### Scaling and Management

#### Manual Scaling
```bash
kubectl scale deployment resorts-lite --replicas=3 -n resorts-lite
```

#### Horizontal Pod Autoscaler (HPA)
To enable auto-scaling based on CPU utilization:
```bash
kubectl autoscale deployment resorts-lite --cpu-percent=70 --min=2 --max=10 -n resorts-lite
```

#### Rolling Updates
```bash
# Update the image
kubectl set image deployment/resorts-lite resorts-lite=<new-image-uri> -n resorts-lite

# Monitor rollout
kubectl rollout status deployment/resorts-lite -n resorts-lite

# Rollback if needed
kubectl rollout undo deployment/resorts-lite -n resorts-lite
```

#### Rollback Instructions
If the deployment fails:
```bash
kubectl rollout undo deployment/resorts-lite -n resorts-lite
kubectl rollout status deployment/resorts-lite -n resorts-lite
```
