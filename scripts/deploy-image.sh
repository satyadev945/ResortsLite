#!/bin/bash
set -e
set -o pipefail

# Deploy script for ResortsLite to AWS EKS

# Ask for AWS details
read -p "Enter AWS region (e.g., us-east-1): " AWS_REGION
read -p "Enter EKS cluster name: " CLUSTER_NAME
read -p "Enter the full image URI (e.g., 123456789012.dkr.ecr.us-east-1.amazonaws.com/resorts-lite:latest): " IMAGE_URI

echo "=== Deploying ResortsLite to EKS ==="
echo "Region: ${AWS_REGION}"
echo "Cluster: ${CLUSTER_NAME}"
echo "Image: ${IMAGE_URI}"
echo ""

# Configure kubectl for the EKS cluster
echo "Configuring kubectl for EKS cluster..."
aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME"

# Check cluster connectivity
echo "Checking cluster connectivity..."
kubectl cluster-info || exit 1

# Collect environment variable values for non-credential config
echo ""
echo "Enter values for environment variables (press Enter to skip and use defaults):"

read -p "Enter DB_URL (or press Enter to skip): " DB_URL_VAL
read -p "Enter REDIS_HOST (or press Enter to skip): " REDIS_HOST_VAL
read -p "Enter REDIS_PORT (or press Enter to skip): " REDIS_PORT_VAL
read -p "Enter REDIS_SSL (or press Enter to skip): " REDIS_SSL_VAL
read -p "Enter PAYMENT_API (or press Enter to skip): " PAYMENT_API_VAL
read -p "Enter PAYMENT_ENDPOINT (or press Enter to skip): " PAYMENT_ENDPOINT_VAL
read -p "Enter INVENTORY_ENDPOINT (or press Enter to skip): " INVENTORY_ENDPOINT_VAL
read -p "Enter NOTIFICATION_ENDPOINT (or press Enter to skip): " NOTIFICATION_ENDPOINT_VAL
read -p "Enter REPORT_PATH (or press Enter to skip): " REPORT_PATH_VAL
read -p "Enter BACKUP_PATH (or press Enter to skip): " BACKUP_PATH_VAL

# Collect credential values (silently)
echo ""
echo "Enter credential values (input will not be echoed):"
read -s -p "Enter DB_USER: " DB_USER_VAL
echo ""
read -s -p "Enter DB_PASSWORD: " DB_PASSWORD_VAL
echo ""
read -s -p "Enter REDIS_PASSWORD: " REDIS_PASSWORD_VAL
echo ""

# Apply namespace
echo "Applying namespace..."
kubectl apply -f kubernetes/namespace.yaml

# Create Secret for credentials
echo "Creating Kubernetes Secret for credentials..."
if [ -n "$DB_USER_VAL" ] && [ -n "$DB_PASSWORD_VAL" ] && [ -n "$REDIS_PASSWORD_VAL" ]; then
    kubectl create secret generic resorts-lite-secrets -n resorts-lite \
        --from-literal=db-user="$DB_USER_VAL" \
        --from-literal=db-password="$DB_PASSWORD_VAL" \
        --from-literal=redis-password="$REDIS_PASSWORD_VAL" \
        --dry-run=client -o yaml | kubectl apply -f -
else
    echo "Warning: Some credential values were empty. Secret may not be complete."
fi

# Replace placeholders in deployment.yaml
echo "Replacing placeholders in deployment.yaml..."
cp kubernetes/deployment.yaml kubernetes/deployment.yaml.bak

sed -i.bak 's|{{IMAGE_URI}}|'"$IMAGE_URI"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{DB_URL}}|'"${DB_URL_VAL:-}"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{REDIS_HOST}}|'"${REDIS_HOST_VAL:-localhost}"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{REDIS_PORT}}|'"${REDIS_PORT_VAL:-6379}"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{REDIS_SSL}}|'"${REDIS_SSL_VAL:-false}"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{PAYMENT_API}}|'"${PAYMENT_API_VAL:-https://payment-svc.default.svc.cluster.local/payments/charge}"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{PAYMENT_ENDPOINT}}|'"${PAYMENT_ENDPOINT_VAL:-https://payment-svc.default.svc.cluster.local/payments/charge}"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{INVENTORY_ENDPOINT}}|'"${INVENTORY_ENDPOINT_VAL:-https://inventory-svc.default.svc.cluster.local/rooms}"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{NOTIFICATION_ENDPOINT}}|'"${NOTIFICATION_ENDPOINT_VAL:-https://notify-svc.default.svc.cluster.local/send}"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{REPORT_PATH}}|'"${REPORT_PATH_VAL:-/app/reports}"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{BACKUP_PATH}}|'"${BACKUP_PATH_VAL:-/app/backups}"'|g' kubernetes/deployment.yaml

# Remove backup file created by sed
rm -f kubernetes/deployment.yaml.bak

# Apply deployment, service, and ingress
echo "Applying deployment..."
kubectl apply -f kubernetes/deployment.yaml

echo "Applying service..."
kubectl apply -f kubernetes/service.yaml

echo "Applying ingress..."
kubectl apply -f kubernetes/ingress.yaml

# Wait for deployment to be ready
echo "Waiting for deployment rollout to complete..."
kubectl rollout status deployment/resorts-lite -n resorts-lite

# Show resources
echo ""
echo "=== Deployment Status ==="
kubectl get pods,svc,ingress -n resorts-lite

# Show application URL
echo ""
echo "=== Application URL ==="
echo "Your application should be accessible at: https://resorts-lite.example.com"
echo ""
echo "=== Deployment Complete ==="
echo "To rollback, run: kubectl rollout undo deployment/resorts-lite -n resorts-lite"
