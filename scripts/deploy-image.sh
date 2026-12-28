#!/bin/bash
# Deploy the pushed image to AWS EKS. Run from the repository root: ./scripts/deploy-image.sh
set -e
set -o pipefail

APP_NAME="resortslite"
NAMESPACE="resortslite"

echo "=== Deploy $APP_NAME to AWS EKS ==="

command -v aws >/dev/null 2>&1 || { echo "The AWS CLI is required."; exit 1; }
command -v kubectl >/dev/null 2>&1 || { echo "kubectl is required."; exit 1; }

read -r -p "Enter the AWS region (for example us-east-1): " AWS_REGION
read -r -p "Enter the EKS cluster name: " CLUSTER_NAME
read -r -p "Enter the image URI (registry/repository:tag): " IMAGE_URI
if [ -z "$AWS_REGION" ] || [ -z "$CLUSTER_NAME" ] || [ -z "$IMAGE_URI" ]; then
    echo "The region, the cluster name and the image URI are required."
    exit 1
fi

# Application settings: press Enter to keep the default shown
read -r -p "Enter value for SPRING_PROFILES_ACTIVE (or press Enter to skip): " SPRING_PROFILES_ACTIVE
SPRING_PROFILES_ACTIVE=${SPRING_PROFILES_ACTIVE:-default}
read -r -p "Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): " SPRING_DATASOURCE_URL
SPRING_DATASOURCE_URL=${SPRING_DATASOURCE_URL:-"jdbc:sqlserver://db-prod.resorts-internal.com:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true"}
read -r -p "Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): " APP_PAYMENT_ENDPOINT
APP_PAYMENT_ENDPOINT=${APP_PAYMENT_ENDPOINT:-"http://payment-svc.internal:9090/charge"}
read -r -p "Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): " APP_INVENTORY_ENDPOINT
APP_INVENTORY_ENDPOINT=${APP_INVENTORY_ENDPOINT:-"http://inventory-svc.internal:8081/rooms"}
read -r -p "Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): " APP_NOTIFICATION_ENDPOINT
APP_NOTIFICATION_ENDPOINT=${APP_NOTIFICATION_ENDPOINT:-"http://notify.internal:7070/send"}

# Credentials: not echoed, stored in the Kubernetes Secret
read -r -p "Enter the database username (DB_USERNAME): " DB_USERNAME
read -r -s -p "Enter the database password (DB_PASSWORD): " DB_PASSWORD
echo
if [ -z "$DB_USERNAME" ] || [ -z "$DB_PASSWORD" ]; then
    echo "DB_USERNAME and DB_PASSWORD are required."
    exit 1
fi

echo "Configuring kubectl for cluster $CLUSTER_NAME in $AWS_REGION ..."
aws eks update-kubeconfig --region $AWS_REGION --name $CLUSTER_NAME || { echo "Could not configure kubectl: check the region, the cluster name and your IAM permissions."; exit 1; }
kubectl cluster-info || exit 1

echo "Applying the namespace ..."
kubectl apply -f kubernetes/namespace.yaml || { echo "Namespace failed."; exit 1; }

echo "Creating the Secret $APP_NAME-secrets ..."
kubectl create secret generic $APP_NAME-secrets -n $NAMESPACE \
    --from-literal=DB_USERNAME="$DB_USERNAME" \
    --from-literal=DB_PASSWORD="$DB_PASSWORD" \
    --dry-run=client -o yaml | kubectl apply -f - || { echo "Secret creation failed."; exit 1; }

echo "Filling in the placeholders ..."
sed -i.bak 's|{{IMAGE_URI}}|'"$IMAGE_URI"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{NAMESPACE}}|'"$NAMESPACE"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{SPRING_PROFILES_ACTIVE}}|'"$SPRING_PROFILES_ACTIVE"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{SPRING_DATASOURCE_URL}}|'"$SPRING_DATASOURCE_URL"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_PAYMENT_ENDPOINT}}|'"$APP_PAYMENT_ENDPOINT"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_INVENTORY_ENDPOINT}}|'"$APP_INVENTORY_ENDPOINT"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_NOTIFICATION_ENDPOINT}}|'"$APP_NOTIFICATION_ENDPOINT"'|g' kubernetes/deployment.yaml
rm -f kubernetes/deployment.yaml.bak

echo "Applying the deployment, service and ingress ..."
kubectl apply -f kubernetes/deployment.yaml || { echo "Deployment failed."; exit 1; }
kubectl apply -f kubernetes/service.yaml || { echo "Service failed."; exit 1; }
kubectl apply -f kubernetes/ingress.yaml || { echo "Ingress failed."; exit 1; }

echo "Waiting for the rollout ..."
if ! kubectl rollout status deployment/$APP_NAME -n $NAMESPACE --timeout=300s; then
    echo "The rollout failed. To roll back run:"
    echo "  kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
    echo "To inspect run:"
    echo "  kubectl describe pods -n $NAMESPACE"
    echo "  kubectl logs deployment/$APP_NAME -n $NAMESPACE"
    exit 1
fi

kubectl get pods,svc,ingress -n $NAMESPACE

INGRESS_HOST=$(kubectl get ingress $APP_NAME-ingress -n $NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
if [ -n "$INGRESS_HOST" ]; then
    echo "Application URL: http://$INGRESS_HOST (host rule: resortslite.example.com)"
else
    echo "The load balancer address is not ready yet. Run: kubectl get ingress -n $NAMESPACE"
fi

echo "Deployment finished. Rollback if needed: kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
