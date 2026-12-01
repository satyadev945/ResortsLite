#!/bin/bash
set -e
set -o pipefail

# ============================================================
# deploy-image.sh — Deploy ResortsLite to AWS EKS
# ============================================================

APP_NAME="resortslite"
NAMESPACE="resortslite"
K8S_DIR="kubernetes"

echo "=============================================="
echo "  ResortsLite — AWS EKS Deployment"
echo "=============================================="

# -------------------------------------------------------
# Collect deployment inputs
# -------------------------------------------------------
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
echo "--- Application Environment Variables ---"
echo "Press Enter to skip any variable (placeholder will remain in manifest)."
echo ""

read -rp "Enter REDIS_HOST (ElastiCache endpoint): " REDIS_HOST_VAL
read -rp "Enter REDIS_PORT [6379]: " REDIS_PORT_VAL
REDIS_PORT_VAL="${REDIS_PORT_VAL:-6379}"
read -rp "Enter REDIS_SSL [false]: " REDIS_SSL_VAL
REDIS_SSL_VAL="${REDIS_SSL_VAL:-false}"

read -rp "Enter SPRING_DATASOURCE_URL (SQL Server JDBC URL): " DB_URL_VAL
read -rp "Enter PAYMENT_API_URL: " PAYMENT_API_VAL
read -rp "Enter APP_PAYMENT_ENDPOINT: " APP_PAYMENT_VAL
read -rp "Enter APP_INVENTORY_ENDPOINT: " APP_INVENTORY_VAL
read -rp "Enter APP_NOTIFICATION_ENDPOINT: " APP_NOTIFICATION_VAL
read -rp "Enter REPORT_BASE_PATH [/var/legacy/reports]: " REPORT_PATH_VAL
REPORT_PATH_VAL="${REPORT_PATH_VAL:-/var/legacy/reports}"
read -rp "Enter BACKUP_PATH [/backups/nightly]: " BACKUP_PATH_VAL
BACKUP_PATH_VAL="${BACKUP_PATH_VAL:-/backups/nightly}"

# -------------------------------------------------------
# Configure kubectl for EKS
# -------------------------------------------------------
echo ""
echo "Configuring kubectl for EKS cluster: $CLUSTER_NAME ..."
aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME"

echo "Verifying cluster connectivity..."
kubectl cluster-info || { echo "ERROR: Cannot connect to EKS cluster."; exit 1; }

# -------------------------------------------------------
# Substitute placeholders in manifests (pipe delimiter)
# -------------------------------------------------------
echo ""
echo "Updating Kubernetes manifests with deployment values..."

# Work on copies to avoid modifying originals
cp -r "$K8S_DIR" /tmp/resortslite-k8s-deploy

DEPLOY_FILE="/tmp/resortslite-k8s-deploy/deployment.yaml"

sed -i 's|{{IMAGE_URI}}|'"$IMAGE_URI"'|g'                         "$DEPLOY_FILE"
sed -i 's|{{REDIS_HOST}}|'"$REDIS_HOST_VAL"'|g'                   "$DEPLOY_FILE"
sed -i 's|{{REDIS_PORT}}|'"$REDIS_PORT_VAL"'|g'                   "$DEPLOY_FILE"
sed -i 's|{{REDIS_SSL}}|'"$REDIS_SSL_VAL"'|g'                     "$DEPLOY_FILE"
sed -i 's|{{SPRING_DATASOURCE_URL}}|'"$DB_URL_VAL"'|g'            "$DEPLOY_FILE"
sed -i 's|{{PAYMENT_API_URL}}|'"$PAYMENT_API_VAL"'|g'             "$DEPLOY_FILE"
sed -i 's|{{APP_PAYMENT_ENDPOINT}}|'"$APP_PAYMENT_VAL"'|g'        "$DEPLOY_FILE"
sed -i 's|{{APP_INVENTORY_ENDPOINT}}|'"$APP_INVENTORY_VAL"'|g'    "$DEPLOY_FILE"
sed -i 's|{{APP_NOTIFICATION_ENDPOINT}}|'"$APP_NOTIFICATION_VAL"'|g' "$DEPLOY_FILE"
sed -i 's|{{REPORT_BASE_PATH}}|'"$REPORT_PATH_VAL"'|g'            "$DEPLOY_FILE"
sed -i 's|{{BACKUP_PATH}}|'"$BACKUP_PATH_VAL"'|g'                 "$DEPLOY_FILE"

# -------------------------------------------------------
# Apply manifests in order
# -------------------------------------------------------
echo ""
echo "Applying Kubernetes manifests..."

echo "[1/4] Applying namespace..."
kubectl apply -f /tmp/resortslite-k8s-deploy/namespace.yaml

echo "[2/4] Applying deployment..."
kubectl apply -f "$DEPLOY_FILE"

echo "[3/4] Applying service..."
kubectl apply -f /tmp/resortslite-k8s-deploy/service.yaml

echo "[4/4] Applying ingress..."
kubectl apply -f /tmp/resortslite-k8s-deploy/ingress.yaml

# -------------------------------------------------------
# Wait for rollout
# -------------------------------------------------------
echo ""
echo "Waiting for deployment rollout..."
kubectl rollout status deployment/"$APP_NAME" -n "$NAMESPACE" --timeout=300s

# -------------------------------------------------------
# Verify resources
# -------------------------------------------------------
echo ""
echo "Verifying deployed resources..."
kubectl get pods,svc,ingress -n "$NAMESPACE"

# -------------------------------------------------------
# Display access URL
# -------------------------------------------------------
echo ""
echo "Fetching application URL..."
INGRESS_HOST=$(kubectl get ingress resortslite-ingress -n "$NAMESPACE" \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || echo "pending")

echo ""
echo "=============================================="
echo "  DEPLOYMENT COMPLETE!"
echo "  Application: $APP_NAME"
echo "  Namespace:   $NAMESPACE"
echo "  Image:       $IMAGE_URI"
if [ "$INGRESS_HOST" != "pending" ] && [ -n "$INGRESS_HOST" ]; then
  echo "  URL:         http://$INGRESS_HOST"
else
  echo "  URL:         (ALB provisioning — check 'kubectl get ingress -n $NAMESPACE' shortly)"
fi
echo "=============================================="
echo ""
echo "Rollback command (if needed):"
echo "  kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"

# Cleanup temp files
rm -rf /tmp/resortslite-k8s-deploy
