#!/bin/bash
# Deploys the pushed ResortsLite image to Azure AKS with kubectl.
# Run from the repository root: ./scripts/deploy-image.sh
set -e
set -o pipefail

APP_NAME="resortslite"
NAMESPACE="resortslite"
MANIFEST_DIR="kubernetes"
BACKUP_DIR=$(mktemp -d)

echo "=== Deploy $APP_NAME to Azure AKS ==="

for tool in az kubectl; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "ERROR: $tool is not installed or not in PATH"
    exit 1
  fi
done

# The manifest is filled in place, so keep the template and restore it when the script ends
cp "$MANIFEST_DIR/deployment.yaml" "$BACKUP_DIR/deployment.yaml"
restore_template() {
  cp "$BACKUP_DIR/deployment.yaml" "$MANIFEST_DIR/deployment.yaml" 2>/dev/null || true
  rm -f "$MANIFEST_DIR/deployment.yaml.bak"
  rm -rf "$BACKUP_DIR"
}
trap restore_template EXIT

rollback_help() {
  echo ""
  echo "The deployment failed. To roll back"
  echo "  kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
  echo "  kubectl rollout status deployment/$APP_NAME -n $NAMESPACE"
  echo "To inspect"
  echo "  kubectl describe pods -n $NAMESPACE"
  echo "  kubectl logs deployment/$APP_NAME -n $NAMESPACE"
}

# Replaces a {{PLACEHOLDER}} in deployment.yaml; the value is escaped for sed
replace_placeholder() {
  local name="$1"
  local value="$2"
  local escaped
  escaped=$(printf '%s' "$value" | sed 's/[&|\\]/\\&/g')
  sed -i.bak 's|{{'"$name"'}}|'"$escaped"'|g' "$MANIFEST_DIR/deployment.yaml"
  rm -f "$MANIFEST_DIR/deployment.yaml.bak"
}

# Asks for a value; when skipped the default is used
ask_value() {
  local name="$1"
  local default="$2"
  local value
  read -r -p "Enter value for $name (or press Enter to skip)${default:+ [default $default]}: " value
  value="${value:-$default}"
  printf '%s' "$value"
}

read -r -p "Enter the Azure resource group: " RESOURCE_GROUP
read -r -p "Enter the AKS cluster name: " CLUSTER_NAME
read -r -p "Enter the image URI (registry/repository:tag): " IMAGE_URI

if [ -z "$RESOURCE_GROUP" ] || [ -z "$CLUSTER_NAME" ] || [ -z "$IMAGE_URI" ]; then
  echo "ERROR: the resource group, the cluster name and the image URI are required"
  exit 1
fi

echo ""
echo "Application settings"
SPRING_PROFILES_ACTIVE=$(ask_value SPRING_PROFILES_ACTIVE prod)
DB_HOST=$(ask_value DB_HOST "")
DB_PORT=$(ask_value DB_PORT 1433)
DB_NAME=$(ask_value DB_NAME ResortsDB)
REDIS_HOST=$(ask_value REDIS_HOST "")
REDIS_PORT=$(ask_value REDIS_PORT 6380)
REDIS_SSL=$(ask_value REDIS_SSL true)
PAYMENT_API_URL=$(ask_value PAYMENT_API_URL http://payment-svc:9090/payments/charge)
PAYMENT_ENDPOINT=$(ask_value PAYMENT_ENDPOINT http://payment-svc.internal:9090/charge)
INVENTORY_ENDPOINT=$(ask_value INVENTORY_ENDPOINT http://inventory-svc.internal:8081/rooms)
NOTIFICATION_ENDPOINT=$(ask_value NOTIFICATION_ENDPOINT http://notify.internal:7070/send)

if [ -z "$DB_HOST" ] || [ -z "$REDIS_HOST" ]; then
  echo "ERROR: DB_HOST and REDIS_HOST are required by the application"
  exit 1
fi

echo ""
echo "Credentials (input is not shown)"
read -r -p "Enter value for DB_USERNAME (or press Enter to skip): " DB_USERNAME
read -r -s -p "Enter value for DB_PASSWORD (or press Enter to skip): " DB_PASSWORD
echo ""
read -r -s -p "Enter value for REDIS_PASSWORD (or press Enter to skip): " REDIS_PASSWORD
echo ""

if [ -z "$DB_USERNAME" ] || [ -z "$DB_PASSWORD" ] || [ -z "$REDIS_PASSWORD" ]; then
  echo "ERROR: DB_USERNAME, DB_PASSWORD and REDIS_PASSWORD are required, none can stay empty"
  exit 1
fi

echo "Configuring kubectl for the cluster..."
if ! az aks get-credentials --resource-group $RESOURCE_GROUP --name $CLUSTER_NAME --overwrite-existing; then
  echo "ERROR: az aks get-credentials failed. Run az login and check the resource group and the cluster name"
  exit 1
fi

kubectl cluster-info || exit 1

echo "Applying the namespace..."
if ! kubectl apply -f "$MANIFEST_DIR/namespace.yaml"; then
  echo "ERROR: could not apply namespace.yaml"
  exit 1
fi

echo "Creating the Secret $APP_NAME-secrets..."
if ! kubectl create secret generic "$APP_NAME-secrets" -n "$NAMESPACE" \
  --from-literal=DB_USERNAME="$DB_USERNAME" \
  --from-literal=DB_PASSWORD="$DB_PASSWORD" \
  --from-literal=REDIS_PASSWORD="$REDIS_PASSWORD" \
  --dry-run=client -o yaml | kubectl apply -f -; then
  echo "ERROR: could not create the Secret"
  exit 1
fi

echo "Filling in the placeholders..."
replace_placeholder IMAGE_URI "$IMAGE_URI"
replace_placeholder NAMESPACE "$NAMESPACE"
replace_placeholder SPRING_PROFILES_ACTIVE "$SPRING_PROFILES_ACTIVE"
replace_placeholder DB_HOST "$DB_HOST"
replace_placeholder DB_PORT "$DB_PORT"
replace_placeholder DB_NAME "$DB_NAME"
replace_placeholder REDIS_HOST "$REDIS_HOST"
replace_placeholder REDIS_PORT "$REDIS_PORT"
replace_placeholder REDIS_SSL "$REDIS_SSL"
replace_placeholder PAYMENT_API_URL "$PAYMENT_API_URL"
replace_placeholder PAYMENT_ENDPOINT "$PAYMENT_ENDPOINT"
replace_placeholder INVENTORY_ENDPOINT "$INVENTORY_ENDPOINT"
replace_placeholder NOTIFICATION_ENDPOINT "$NOTIFICATION_ENDPOINT"

echo "Applying the manifests..."
for manifest in deployment service ingress; do
  if ! kubectl apply -f "$MANIFEST_DIR/$manifest.yaml"; then
    echo "ERROR: could not apply $manifest.yaml"
    rollback_help
    exit 1
  fi
done

echo "Waiting for the rollout..."
if ! kubectl rollout status deployment/$APP_NAME -n $NAMESPACE --timeout=300s; then
  echo "ERROR: the rollout did not finish"
  rollback_help
  exit 1
fi

echo ""
kubectl get pods,svc,ingress -n "$NAMESPACE"

APP_IP=$(kubectl get ingress "$APP_NAME-ingress" -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
echo ""
if [ -n "$APP_IP" ]; then
  echo "Application URL: http://$APP_IP/ (host $APP_NAME.example.com, send it in the Host header or map it in DNS)"
else
  echo "The ingress has no address yet. Check again with kubectl get ingress -n $NAMESPACE"
fi

echo ""
echo "To roll back later: kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
echo "=== Deployment finished ==="
