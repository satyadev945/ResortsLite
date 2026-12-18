#!/bin/bash
# Deploys the pushed ResortsLite image to AWS EKS with kubectl.
# Run from the repository root: ./scripts/deploy-image.sh
set -e
set -o pipefail

APP_NAME="resortslite"
NAMESPACE="resortslite"

command -v aws >/dev/null 2>&1 || { echo "The AWS CLI is required."; exit 1; }
command -v kubectl >/dev/null 2>&1 || { echo "kubectl is required."; exit 1; }

echo "=== ResortsLite: deploy to AWS EKS ==="
read -r -p "Enter AWS region (for example us-east-1): " AWS_REGION
read -r -p "Enter EKS cluster name: " CLUSTER_NAME
read -r -p "Enter the full image URI (registry/repository:tag): " IMAGE_URI

if [ -z "$AWS_REGION" ] || [ -z "$CLUSTER_NAME" ] || [ -z "$IMAGE_URI" ]; then
  echo "Region, cluster name and image URI are required."
  exit 1
fi

read -r -p "Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): " APP_PAYMENT_ENDPOINT
read -r -p "Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): " APP_INVENTORY_ENDPOINT
read -r -p "Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): " APP_NOTIFICATION_ENDPOINT
# A skipped value keeps the default of application.properties.
APP_PAYMENT_ENDPOINT=${APP_PAYMENT_ENDPOINT:-http://payment-svc.internal:9090/charge}
APP_INVENTORY_ENDPOINT=${APP_INVENTORY_ENDPOINT:-http://inventory-svc.internal:8081/rooms}
APP_NOTIFICATION_ENDPOINT=${APP_NOTIFICATION_ENDPOINT:-http://notify.internal:7070/send}

# The application has no credential: the H2 datasource has an empty password and no Secret is needed.

echo "Configuring kubectl for the EKS cluster..."
aws eks update-kubeconfig --region $AWS_REGION --name $CLUSTER_NAME || { echo "Could not configure kubectl for the cluster $CLUSTER_NAME."; exit 1; }
kubectl cluster-info || exit 1

echo "Replacing the placeholders..."
sed -i.bak 's|{{IMAGE_URI}}|'$IMAGE_URI'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{NAMESPACE}}|'$NAMESPACE'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_PAYMENT_ENDPOINT}}|'$APP_PAYMENT_ENDPOINT'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_INVENTORY_ENDPOINT}}|'$APP_INVENTORY_ENDPOINT'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_NOTIFICATION_ENDPOINT}}|'$APP_NOTIFICATION_ENDPOINT'|g' kubernetes/deployment.yaml
rm -f kubernetes/deployment.yaml.bak

echo "Applying the namespace..."
kubectl apply -f kubernetes/namespace.yaml || { echo "Namespace apply failed."; exit 1; }

echo "Creating the ConfigMap with the container paths..."
kubectl create configmap ${APP_NAME}-spring-config -n $NAMESPACE \
  --from-literal=application.properties="app.report.base-path=/app/reports/
app.backup.path=/app/backups/" \
  --dry-run=client -o yaml | kubectl apply -f - || { echo "ConfigMap apply failed."; exit 1; }

echo "Applying the deployment, service and ingress..."
kubectl apply -f kubernetes/deployment.yaml || { echo "Deployment apply failed."; exit 1; }
kubectl apply -f kubernetes/service.yaml || { echo "Service apply failed."; exit 1; }
kubectl apply -f kubernetes/ingress.yaml || { echo "Ingress apply failed."; exit 1; }

echo "Waiting for the rollout..."
if ! kubectl rollout status deployment/$APP_NAME -n $NAMESPACE --timeout=300s; then
  echo "The rollout failed. Roll back with:"
  echo "  kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
  echo "Inspect with: kubectl describe pods -n $NAMESPACE ; kubectl logs deployment/$APP_NAME -n $NAMESPACE"
  exit 1
fi

kubectl get pods,svc,ingress -n $NAMESPACE

INGRESS_HOST=$(kubectl get ingress ${APP_NAME}-ingress -n $NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
if [ -n "$INGRESS_HOST" ]; then
  echo "Application URL: http://$INGRESS_HOST"
else
  echo "The load balancer address is not ready yet. Check: kubectl get ingress -n $NAMESPACE"
fi
echo "Deployment finished."
