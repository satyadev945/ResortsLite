#!/bin/bash
# Deploys the pushed resortslite image to Azure AKS with kubectl.
# Run from the repository root: ./scripts/deploy-image.sh
set -e
set -o pipefail

APP_NAME="resortslite"
NAMESPACE="resortslite"
DEPLOYMENT_FILE="kubernetes/deployment.yaml"
DEPLOYMENT_BACKUP="$(mktemp)"

command -v az >/dev/null 2>&1 || { echo "Azure CLI (az) is required"; exit 1; }
command -v kubectl >/dev/null 2>&1 || { echo "kubectl is required"; exit 1; }

# Keep the template: the placeholders are filled in the file and restored on exit
cp "$DEPLOYMENT_FILE" "$DEPLOYMENT_BACKUP"
cleanup() {
    cp "$DEPLOYMENT_BACKUP" "$DEPLOYMENT_FILE"
    rm -f "$DEPLOYMENT_BACKUP" "$DEPLOYMENT_FILE.bak"
}
trap cleanup EXIT

# Escape the characters that are special in a sed replacement with the | delimiter
esc() {
    printf '%s' "$1" | sed -e 's/[&|\\]/\\&/g'
}

echo "=== Deploy ${APP_NAME} to Azure AKS ==="
read -r -p "Enter the Azure resource group: " RESOURCE_GROUP
read -r -p "Enter the AKS cluster name: " CLUSTER_NAME
read -r -p "Enter the image URI (registry/path:tag, e.g. myacr.azurecr.io/${APP_NAME}:latest): " IMAGE_URI

if [ -z "$RESOURCE_GROUP" ] || [ -z "$CLUSTER_NAME" ] || [ -z "$IMAGE_URI" ]; then
    echo "Resource group, cluster name and image URI are required"
    exit 1
fi

DEFAULT_SPRING_DATASOURCE_URL="jdbc:sqlserver://db-prod.resorts-internal.com:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true"
DEFAULT_SPRING_DATASOURCE_USERNAME="admin"
DEFAULT_APP_PAYMENT_ENDPOINT="http://payment-svc.internal:9090/charge"
DEFAULT_APP_INVENTORY_ENDPOINT="http://inventory-svc.internal:8081/rooms"
DEFAULT_APP_NOTIFICATION_ENDPOINT="http://notify.internal:7070/send"

read -r -p "Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): " SPRING_DATASOURCE_URL
read -r -p "Enter value for SPRING_DATASOURCE_USERNAME (or press Enter to skip): " SPRING_DATASOURCE_USERNAME
read -r -p "Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): " APP_PAYMENT_ENDPOINT
read -r -p "Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): " APP_INVENTORY_ENDPOINT
read -r -p "Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): " APP_NOTIFICATION_ENDPOINT
read -r -s -p "Enter value for DB_PASSWORD (input hidden): " DB_PASSWORD
echo

if [ -z "$DB_PASSWORD" ]; then
    echo "DB_PASSWORD is required"
    exit 1
fi

# A skipped value keeps the application's configured default
SPRING_DATASOURCE_URL="${SPRING_DATASOURCE_URL:-$DEFAULT_SPRING_DATASOURCE_URL}"
SPRING_DATASOURCE_USERNAME="${SPRING_DATASOURCE_USERNAME:-$DEFAULT_SPRING_DATASOURCE_USERNAME}"
APP_PAYMENT_ENDPOINT="${APP_PAYMENT_ENDPOINT:-$DEFAULT_APP_PAYMENT_ENDPOINT}"
APP_INVENTORY_ENDPOINT="${APP_INVENTORY_ENDPOINT:-$DEFAULT_APP_INVENTORY_ENDPOINT}"
APP_NOTIFICATION_ENDPOINT="${APP_NOTIFICATION_ENDPOINT:-$DEFAULT_APP_NOTIFICATION_ENDPOINT}"

echo "Configuring kubectl for the AKS cluster..."
if ! az aks get-credentials --resource-group $RESOURCE_GROUP --name $CLUSTER_NAME --overwrite-existing; then
    echo "az aks get-credentials failed. Check the resource group, the cluster name and az login."
    exit 1
fi
kubectl cluster-info || exit 1

echo "Filling the placeholders in ${DEPLOYMENT_FILE}..."
sed -i.bak 's|{{IMAGE_URI}}|'"$(esc "$IMAGE_URI")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{NAMESPACE}}|'"$(esc "$NAMESPACE")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{SPRING_DATASOURCE_URL}}|'"$(esc "$SPRING_DATASOURCE_URL")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{SPRING_DATASOURCE_USERNAME}}|'"$(esc "$SPRING_DATASOURCE_USERNAME")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_PAYMENT_ENDPOINT}}|'"$(esc "$APP_PAYMENT_ENDPOINT")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_INVENTORY_ENDPOINT}}|'"$(esc "$APP_INVENTORY_ENDPOINT")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_NOTIFICATION_ENDPOINT}}|'"$(esc "$APP_NOTIFICATION_ENDPOINT")"'|g' kubernetes/deployment.yaml
rm -f kubernetes/deployment.yaml.bak

echo "Applying the namespace..."
kubectl apply -f kubernetes/namespace.yaml || { echo "Applying namespace.yaml failed"; exit 1; }

echo "Creating the Secret ${APP_NAME}-secrets..."
kubectl create secret generic ${APP_NAME}-secrets -n ${NAMESPACE} --from-literal=DB_PASSWORD="$DB_PASSWORD" --dry-run=client -o yaml | kubectl apply -f - || { echo "Creating the Secret failed"; exit 1; }

echo "Applying the deployment, service and ingress..."
kubectl apply -f kubernetes/deployment.yaml || { echo "Applying deployment.yaml failed"; exit 1; }
kubectl apply -f kubernetes/service.yaml || { echo "Applying service.yaml failed"; exit 1; }
kubectl apply -f kubernetes/ingress.yaml || { echo "Applying ingress.yaml failed"; exit 1; }

echo "Waiting for the rollout..."
if ! kubectl rollout status deployment/${APP_NAME} -n ${NAMESPACE} --timeout=300s; then
    echo "Rollout failed. To go back to the previous version run"
    echo "  kubectl rollout undo deployment/${APP_NAME} -n ${NAMESPACE}"
    echo "To investigate run"
    echo "  kubectl describe pods -n ${NAMESPACE} -l app=${APP_NAME}"
    echo "  kubectl logs -n ${NAMESPACE} -l app=${APP_NAME} --tail=100"
    exit 1
fi

kubectl get pods,svc,ingress -n ${NAMESPACE}

INGRESS_IP=$(kubectl get ingress ${APP_NAME}-ingress -n ${NAMESPACE} -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
if [ -n "$INGRESS_IP" ]; then
    echo "Application URL: http://${INGRESS_IP}/  (host header ${APP_NAME}.example.com)"
else
    echo "The ingress has no address yet. Application URL: http://${APP_NAME}.example.com/"
    echo "Check later with: kubectl get ingress -n ${NAMESPACE}"
fi
echo "Deployment finished."
