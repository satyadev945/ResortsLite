#!/bin/bash
# Deploys the pushed resortslite image to Azure AKS with kubectl.
# Run from the repository root: ./scripts/deploy-image.sh
set -e
set -o pipefail

APP_NAME="resortslite"
NAMESPACE="resortslite"

echo "=== Deploy $APP_NAME to Azure AKS ==="

for TOOL in az kubectl; do
    if ! command -v "$TOOL" >/dev/null 2>&1; then
        echo "ERROR: $TOOL is not installed or not in PATH"
        exit 1
    fi
done

read -r -p "Enter the Azure resource group: " RESOURCE_GROUP
read -r -p "Enter the AKS cluster name: " CLUSTER_NAME
read -r -p "Enter the image URI (registry/repository:tag): " IMAGE_URI
if [ -z "$RESOURCE_GROUP" ] || [ -z "$CLUSTER_NAME" ] || [ -z "$IMAGE_URI" ]; then
    echo "ERROR: resource group, cluster name and image URI are required"
    exit 1
fi

# Application settings (placeholders in kubernetes/deployment.yaml)
read -r -p "Enter value for DB_HOST (or press Enter to skip): " DB_HOST
read -r -p "Enter value for DB_PORT (or press Enter to skip, default 1433): " DB_PORT
read -r -p "Enter value for DB_NAME (or press Enter to skip, default ResortsDB): " DB_NAME
read -r -p "Enter value for REDIS_HOST (or press Enter to skip): " REDIS_HOST
read -r -p "Enter value for REDIS_PORT (or press Enter to skip, default 6380): " REDIS_PORT
read -r -p "Enter value for REDIS_SSL (or press Enter to skip, default true): " REDIS_SSL
read -r -p "Enter value for PAYMENT_API_URL (or press Enter to skip): " PAYMENT_API_URL
DB_PORT=${DB_PORT:-1433}
DB_NAME=${DB_NAME:-ResortsDB}
REDIS_PORT=${REDIS_PORT:-6380}
REDIS_SSL=${REDIS_SSL:-true}
PAYMENT_API_URL=${PAYMENT_API_URL:-http://payment-svc.internal:9090/payments/charge}

# Credentials (stored in the Kubernetes Secret ${APP_NAME}-secrets)
read -r -p "Enter value for DB_USERNAME: " DB_USERNAME
read -r -s -p "Enter value for DB_PASSWORD (hidden): " DB_PASSWORD
echo ""
read -r -s -p "Enter value for REDIS_PASSWORD (hidden): " REDIS_PASSWORD
echo ""

if [ -z "$DB_HOST" ] || [ -z "$REDIS_HOST" ] || [ -z "$DB_USERNAME" ] || [ -z "$DB_PASSWORD" ]; then
    echo "WARNING: DB_HOST, DB_USERNAME, DB_PASSWORD or REDIS_HOST is empty, the application will not start without them"
fi

echo "Configuring kubectl for the AKS cluster..."
if ! az aks get-credentials --resource-group $RESOURCE_GROUP --name $CLUSTER_NAME --overwrite-existing; then
    echo "ERROR: az aks get-credentials failed. Check the resource group, the cluster name and az login"
    exit 1
fi
kubectl cluster-info || exit 1

# Placeholders are replaced in the manifest; the original is restored when the script ends
BACKUP_DIR=$(mktemp -d)
cp kubernetes/deployment.yaml "$BACKUP_DIR/deployment.yaml"
restore_manifest() {
    cp "$BACKUP_DIR/deployment.yaml" kubernetes/deployment.yaml
    rm -f kubernetes/deployment.yaml.bak
    rm -rf "$BACKUP_DIR"
}
trap restore_manifest EXIT

echo "Applying the namespace..."
kubectl apply -f kubernetes/namespace.yaml || { echo "ERROR: namespace apply failed"; exit 1; }

echo "Creating the Secret ${APP_NAME}-secrets..."
kubectl create secret generic ${APP_NAME}-secrets -n ${NAMESPACE} \
    --from-literal=DB_USERNAME="$DB_USERNAME" \
    --from-literal=DB_PASSWORD="$DB_PASSWORD" \
    --from-literal=REDIS_PASSWORD="$REDIS_PASSWORD" \
    --dry-run=client -o yaml | kubectl apply -f - || { echo "ERROR: secret creation failed"; exit 1; }

echo "Replacing the placeholders in kubernetes/deployment.yaml..."
sed -i.bak 's|{{IMAGE_URI}}|'"$IMAGE_URI"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{NAMESPACE}}|'"$NAMESPACE"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{DB_HOST}}|'"$DB_HOST"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{DB_PORT}}|'"$DB_PORT"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{DB_NAME}}|'"$DB_NAME"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{REDIS_HOST}}|'"$REDIS_HOST"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{REDIS_PORT}}|'"$REDIS_PORT"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{REDIS_SSL}}|'"$REDIS_SSL"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{PAYMENT_API_URL}}|'"$PAYMENT_API_URL"'|g' kubernetes/deployment.yaml
rm -f kubernetes/deployment.yaml.bak

echo "Applying the manifests..."
kubectl apply -f kubernetes/deployment.yaml || { echo "ERROR: deployment apply failed"; exit 1; }
kubectl apply -f kubernetes/service.yaml || { echo "ERROR: service apply failed"; exit 1; }
kubectl apply -f kubernetes/ingress.yaml || { echo "ERROR: ingress apply failed"; exit 1; }

echo "Waiting for the rollout..."
if ! kubectl rollout status deployment/${APP_NAME} -n ${NAMESPACE} --timeout=300s; then
    echo "ERROR: the rollout did not finish"
    echo "Rollback with: kubectl rollout undo deployment/${APP_NAME} -n ${NAMESPACE}"
    echo "Inspect with: kubectl describe pods -n ${NAMESPACE} and kubectl logs deployment/${APP_NAME} -n ${NAMESPACE}"
    exit 1
fi

kubectl get pods,svc,ingress -n ${NAMESPACE}

INGRESS_ADDRESS=$(kubectl get ingress ${APP_NAME}-ingress -n ${NAMESPACE} -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
if [ -n "$INGRESS_ADDRESS" ]; then
    echo "Application URL: http://${INGRESS_ADDRESS}/ (host header ${APP_NAME}.example.com)"
else
    echo "The ingress has no address yet. Check again with: kubectl get ingress -n ${NAMESPACE}"
fi
echo "Health check: /actuator/health"
echo "Rollback if needed: kubectl rollout undo deployment/${APP_NAME} -n ${NAMESPACE}"
