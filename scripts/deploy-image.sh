#!/bin/bash
set -e
set -o pipefail

# deploy-image.sh — Deploy the ResortsLite container image to AWS EKS
# Usage: ./scripts/deploy-image.sh

echo "=== ResortsLite Deploy to AWS EKS ==="

# --- Ask for AWS region ---
read -p "Enter AWS region (e.g. us-east-1): " AWS_REGION

# --- Ask for EKS cluster name ---
read -p "Enter EKS cluster name: " CLUSTER_NAME

# --- Ask for image URI ---
read -p "Enter full image URI (e.g. 123456789012.dkr.ecr.us-east-1.amazonaws.com/resortslite:latest): " IMAGE_URI

# --- Ask for environment variables ---
read -p "Enter DB_HOST (or press Enter to skip): " DB_HOST
read -p "Enter DB_PORT (default 1433, or press Enter to skip): " DB_PORT
DB_PORT="${DB_PORT:-1433}"
read -p "Enter DB_NAME (default ResortsDB, or press Enter to skip): " DB_NAME
DB_NAME="${DB_NAME:-ResortsDB}"
read -p "Enter DB_USERNAME (or press Enter to skip): " DB_USERNAME
read -s -p "Enter DB_PASSWORD (or press Enter to skip): " DB_PASSWORD
echo ""
read -p "Enter PAYMENT_ENDPOINT (or press Enter to skip): " PAYMENT_ENDPOINT
read -p "Enter INVENTORY_ENDPOINT (or press Enter to skip): " INVENTORY_ENDPOINT
read -p "Enter NOTIFICATION_ENDPOINT (or press Enter to skip): " NOTIFICATION_ENDPOINT

# --- Derive project name ---
PROJECT_NAME="ResortsLite"
NAME=$(echo "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//;s/-*$//')

# --- Configure kubectl for EKS ---
echo "Configuring kubectl for EKS cluster: $CLUSTER_NAME"
aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME"

# --- Check cluster connectivity ---
echo "Checking cluster connectivity..."
kubectl cluster-info || exit 1

# --- Apply namespace ---
echo "Applying namespace..."
kubectl apply -f kubernetes/namespace.yaml

# --- Create Kubernetes Secret for credentials ---
echo "Creating Kubernetes Secret for credentials..."
kubectl create secret generic ${NAME}-secrets -n ${NAME} \
  --from-literal=db-username="$DB_USERNAME" \
  --from-literal=db-password="$DB_PASSWORD" \
  --dry-run=client -o yaml | kubectl apply -f -

# --- Replace placeholders in deployment.yaml ---
echo "Replacing placeholders in deployment.yaml..."
sed -i.bak "s|{{IMAGE_URI}}|$IMAGE_URI|g" kubernetes/deployment.yaml
sed -i.bak "s|{{NAMESPACE}}|$NAME|g" kubernetes/deployment.yaml
sed -i.bak "s|{{DB_HOST}}|$DB_HOST|g" kubernetes/deployment.yaml
sed -i.bak "s|{{DB_PORT}}|$DB_PORT|g" kubernetes/deployment.yaml
sed -i.bak "s|{{DB_NAME}}|$DB_NAME|g" kubernetes/deployment.yaml
sed -i.bak "s|{{PAYMENT_ENDPOINT}}|$PAYMENT_ENDPOINT|g" kubernetes/deployment.yaml
sed -i.bak "s|{{INVENTORY_ENDPOINT}}|$INVENTORY_ENDPOINT|g" kubernetes/deployment.yaml
sed -i.bak "s|{{NOTIFICATION_ENDPOINT}}|$NOTIFICATION_ENDPOINT|g" kubernetes/deployment.yaml

# Remove backup files
rm -f kubernetes/deployment.yaml.bak

# --- Apply deployment ---
echo "Applying deployment..."
kubectl apply -f kubernetes/deployment.yaml

# --- Apply service ---
echo "Applying service..."
kubectl apply -f kubernetes/service.yaml

# --- Apply ingress ---
echo "Applying ingress..."
kubectl apply -f kubernetes/ingress.yaml

# --- Wait for rollout ---
echo "Waiting for deployment rollout..."
kubectl rollout status deployment/${NAME} -n ${NAME}

# --- Show pods, services, and ingress ---
echo "=== Pods ==="
kubectl get pods -n ${NAME}
echo "=== Services ==="
kubectl get svc -n ${NAME}
echo "=== Ingress ==="
kubectl get ingress -n ${NAME}

# --- Show application URL ---
echo "=== Application URL ==="
kubectl get ingress ${NAME}-ingress -n ${NAME} -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'

echo ""
echo "=== Deployment complete ==="
echo "To rollback: kubectl rollout undo deployment/${NAME} -n ${NAME}"
