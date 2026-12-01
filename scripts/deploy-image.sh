#!/bin/bash
set -e
set -o pipefail

# =============================================================
# deploy-image.sh — Deploy ResortsLite to AWS EKS
# Usage: ./scripts/deploy-image.sh
# Run from repository root directory
# =============================================================

APP_NAME="resortslite"
NAMESPACE="resortslite"
K8S_DIR="kubernetes"

echo "=============================================="
echo "  ResortsLite — AWS EKS Deployment Script"
echo "=============================================="
echo ""

# ---- Collect deployment inputs ----
read -rp "Enter AWS Region (e.g. us-east-1): " AWS_REGION
if [ -z "$AWS_REGION" ]; then
  echo "ERROR: AWS Region is required."
  exit 1
fi

read -rp "Enter EKS Cluster Name: " CLUSTER_NAME
if [ -z "$CLUSTER_NAME" ]; then
  echo "ERROR: EKS Cluster Name is required."
  exit 1
fi

read -rp "Enter full Docker image URI (e.g. 123456789.dkr.ecr.us-east-1.amazonaws.com/resortslite:latest): " IMAGE_URI
if [ -z "$IMAGE_URI" ]; then
  echo "ERROR: Docker image URI is required."
  exit 1
fi

echo ""
echo "---- Application Environment Variables ----"
echo "Press Enter to skip any variable (default placeholder will be used)."
echo ""

read -rp "Enter SPRING_DATASOURCE_URL (e.g. jdbc:sqlserver://host:1433;databaseName=ResortsDB): " SPRING_DATASOURCE_URL
SPRING_DATASOURCE_URL="${SPRING_DATASOURCE_URL:-jdbc:sqlserver://localhost:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true}"

read -rp "Enter SPRING_DATASOURCE_USERNAME [admin]: " SPRING_DATASOURCE_USERNAME
SPRING_DATASOURCE_USERNAME="${SPRING_DATASOURCE_USERNAME:-admin}"

read -rsp "Enter SPRING_DATASOURCE_PASSWORD: " SPRING_DATASOURCE_PASSWORD
echo ""
SPRING_DATASOURCE_PASSWORD="${SPRING_DATASOURCE_PASSWORD:-changeme}"

read -rp "Enter REDIS_HOST (ElastiCache primary endpoint): " REDIS_HOST
REDIS_HOST="${REDIS_HOST:-localhost}"

read -rp "Enter REDIS_PORT [6379]: " REDIS_PORT
REDIS_PORT="${REDIS_PORT:-6379}"

read -rp "Enter PAYMENT_API_URL [http://payment-service.default.svc.cluster.local:9090/payments/charge]: " PAYMENT_API_URL
PAYMENT_API_URL="${PAYMENT_API_URL:-http://payment-service.default.svc.cluster.local:9090/payments/charge}"

read -rp "Enter APP_PAYMENT_ENDPOINT [http://payment-service:9090/charge]: " APP_PAYMENT_ENDPOINT
APP_PAYMENT_ENDPOINT="${APP_PAYMENT_ENDPOINT:-http://payment-service:9090/charge}"

read -rp "Enter APP_INVENTORY_ENDPOINT [http://inventory-service:8081/rooms]: " APP_INVENTORY_ENDPOINT
APP_INVENTORY_ENDPOINT="${APP_INVENTORY_ENDPOINT:-http://inventory-service:8081/rooms}"

read -rp "Enter APP_NOTIFICATION_ENDPOINT [http://notification-service:7070/send]: " APP_NOTIFICATION_ENDPOINT
APP_NOTIFICATION_ENDPOINT="${APP_NOTIFICATION_ENDPOINT:-http://notification-service:7070/send}"

read -rp "Enter REPORT_BASE_PATH [/tmp/reports/]: " REPORT_BASE_PATH
REPORT_BASE_PATH="${REPORT_BASE_PATH:-/tmp/reports/}"

read -rp "Enter BACKUP_PATH [/tmp/backups/]: " BACKUP_PATH
BACKUP_PATH="${BACKUP_PATH:-/tmp/backups/}"

echo ""
echo "---- Configuring kubectl for EKS ----"
aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME"
echo "kubectl configured for cluster: $CLUSTER_NAME"

echo ""
echo "---- Verifying cluster connectivity ----"
kubectl cluster-info || { echo "ERROR: Cannot connect to EKS cluster. Check your credentials and cluster name."; exit 1; }

echo ""
echo "---- Updating Kubernetes manifests ----"

# Work on copies to avoid modifying originals
cp -r "$K8S_DIR" /tmp/resortslite-k8s-deploy

# Replace all placeholders using pipe delimiter
sed -i 's|{{IMAGE_URI}}|'"$IMAGE_URI"'|g'                                         /tmp/resortslite-k8s-deploy/deployment.yaml
sed -i 's|{{SPRING_DATASOURCE_URL}}|'"$SPRING_DATASOURCE_URL"'|g'                 /tmp/resortslite-k8s-deploy/deployment.yaml
sed -i 's|{{SPRING_DATASOURCE_USERNAME}}|'"$SPRING_DATASOURCE_USERNAME"'|g'       /tmp/resortslite-k8s-deploy/deployment.yaml
sed -i 's|{{SPRING_DATASOURCE_PASSWORD}}|'"$SPRING_DATASOURCE_PASSWORD"'|g'       /tmp/resortslite-k8s-deploy/deployment.yaml
sed -i 's|{{REDIS_HOST}}|'"$REDIS_HOST"'|g'                                       /tmp/resortslite-k8s-deploy/deployment.yaml
sed -i 's|{{REDIS_PORT}}|'"$REDIS_PORT"'|g'                                       /tmp/resortslite-k8s-deploy/deployment.yaml
sed -i 's|{{PAYMENT_API_URL}}|'"$PAYMENT_API_URL"'|g'                             /tmp/resortslite-k8s-deploy/deployment.yaml
sed -i 's|{{APP_PAYMENT_ENDPOINT}}|'"$APP_PAYMENT_ENDPOINT"'|g'                   /tmp/resortslite-k8s-deploy/deployment.yaml
sed -i 's|{{APP_INVENTORY_ENDPOINT}}|'"$APP_INVENTORY_ENDPOINT"'|g'               /tmp/resortslite-k8s-deploy/deployment.yaml
sed -i 's|{{APP_NOTIFICATION_ENDPOINT}}|'"$APP_NOTIFICATION_ENDPOINT"'|g'         /tmp/resortslite-k8s-deploy/deployment.yaml
sed -i 's|{{REPORT_BASE_PATH}}|'"$REPORT_BASE_PATH"'|g'                           /tmp/resortslite-k8s-deploy/deployment.yaml
sed -i 's|{{BACKUP_PATH}}|'"$BACKUP_PATH"'|g'                                     /tmp/resortslite-k8s-deploy/deployment.yaml

echo "Manifests updated with provided values."

echo ""
echo "---- Applying Kubernetes manifests ----"

echo "Applying namespace..."
kubectl apply -f /tmp/resortslite-k8s-deploy/namespace.yaml

echo "Applying deployment..."
kubectl apply -f /tmp/resortslite-k8s-deploy/deployment.yaml

echo "Applying service..."
kubectl apply -f /tmp/resortslite-k8s-deploy/service.yaml

echo "Applying ingress..."
kubectl apply -f /tmp/resortslite-k8s-deploy/ingress.yaml

echo ""
echo "---- Waiting for deployment rollout ----"
kubectl rollout status deployment/"$APP_NAME" -n "$NAMESPACE" --timeout=300s

echo ""
echo "---- Verifying deployed resources ----"
kubectl get pods,svc,ingress -n "$NAMESPACE"

echo ""
echo "---- Application Access ----"
INGRESS_HOST=$(kubectl get ingress resortslite-ingress -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || echo "pending")
if [ "$INGRESS_HOST" != "pending" ] && [ -n "$INGRESS_HOST" ]; then
  echo "Application URL: http://$INGRESS_HOST"
else
  echo "Ingress hostname is still provisioning. Run the following to check:"
  echo "  kubectl get ingress resortslite-ingress -n $NAMESPACE"
fi

echo ""
echo "---- Rollback Instructions ----"
echo "To rollback to the previous version, run:"
echo "  kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"

echo ""
echo "=============================================="
echo "  Deployment Complete!"
echo "  Namespace : $NAMESPACE"
echo "  Image     : $IMAGE_URI"
echo "=============================================="

# Cleanup temp files
rm -rf /tmp/resortslite-k8s-deploy
