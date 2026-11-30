#!/bin/bash
# Deploys the pushed image of Mono-Jav-Mqqsl-db-1 to Azure AKS with kubectl.
# Run from the repository root: ./scripts/deploy-image.sh
set -e
set -o pipefail

APP_NAME="mono-jav-mqqsl-db-1"
NAMESPACE="mono-jav-mqqsl-db-1"
SECRET_NAME="${APP_NAME}-secrets"
DEPLOYMENT_FILE="kubernetes/deployment.yaml"
TEMPLATE_COPY="$(mktemp)"

command -v az >/dev/null 2>&1 || { echo "The Azure CLI (az) is required."; exit 1; }
command -v kubectl >/dev/null 2>&1 || { echo "kubectl is required."; exit 1; }

cp "$DEPLOYMENT_FILE" "$TEMPLATE_COPY"
# Restore the placeholders in deployment.yaml and remove the sed copies when the script ends
cleanup() {
  cp "$TEMPLATE_COPY" "$DEPLOYMENT_FILE" 2>/dev/null || true
  rm -f "$TEMPLATE_COPY" "${DEPLOYMENT_FILE}.bak"
}
trap cleanup EXIT

rollback_help() {
  echo ""
  echo "Deployment failed. To roll back"
  echo "  kubectl rollout undo deployment/${APP_NAME} -n ${NAMESPACE}"
  echo "  kubectl rollout status deployment/${APP_NAME} -n ${NAMESPACE}"
  echo "To inspect the failure"
  echo "  kubectl describe pods -n ${NAMESPACE}"
  echo "  kubectl logs deployment/${APP_NAME} -n ${NAMESPACE}"
}

# Escapes a value for the replacement part of a sed command with the pipe delimiter
sed_escape() {
  printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g'
}

# Replaces the placeholder $1 with the value $2 in deployment.yaml
replace_placeholder() {
  local escaped
  escaped=$(sed_escape "$2")
  sed -i.bak "s|{{$1}}|${escaped}|g" "$DEPLOYMENT_FILE"
  rm -f "${DEPLOYMENT_FILE}.bak"
}

echo "=== Deploy ${APP_NAME} to Azure AKS ==="
read -r -p "Enter the Azure resource group: " RESOURCE_GROUP
read -r -p "Enter the AKS cluster name: " CLUSTER_NAME
read -r -p "Enter the image URI (registry/repository:tag, for example myacr.azurecr.io/${APP_NAME}:latest): " IMAGE_URI

if [ -z "$RESOURCE_GROUP" ] || [ -z "$CLUSTER_NAME" ] || [ -z "$IMAGE_URI" ]; then
  echo "The resource group, the cluster name and the image URI are required."
  exit 1
fi

read -r -p "Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): " SPRING_DATASOURCE_URL
read -r -p "Enter value for REDIS_HOST (or press Enter to skip): " REDIS_HOST
read -r -p "Enter value for PAYMENT_API_URL (or press Enter to skip): " PAYMENT_API_URL

read -r -p "Enter value for DB_USERNAME (input is hidden, press Enter to skip): " -s DB_USERNAME
echo ""
read -r -p "Enter value for DB_PASSWORD (input is hidden, press Enter to skip): " -s DB_PASSWORD
echo ""
read -r -p "Enter value for REDIS_ACCESS_KEY (input is hidden, press Enter to skip): " -s REDIS_ACCESS_KEY
echo ""

echo "Configuring kubectl for the cluster..."
if ! az aks get-credentials --resource-group "$RESOURCE_GROUP" --name "$CLUSTER_NAME" --overwrite-existing; then
  echo "az aks get-credentials failed. Check the Azure login (az login), the resource group and the cluster name."
  exit 1
fi

kubectl cluster-info || exit 1

echo "Applying the namespace..."
if ! kubectl apply -f kubernetes/namespace.yaml; then
  echo "Applying namespace.yaml failed."
  rollback_help
  exit 1
fi

echo "Creating the secret ${SECRET_NAME}..."
if ! kubectl create secret generic "$SECRET_NAME" -n "$NAMESPACE" \
  --from-literal=DB_USERNAME="$DB_USERNAME" \
  --from-literal=DB_PASSWORD="$DB_PASSWORD" \
  --from-literal=REDIS_ACCESS_KEY="$REDIS_ACCESS_KEY" \
  --dry-run=client -o yaml | kubectl apply -f -; then
  echo "Creating the secret failed."
  rollback_help
  exit 1
fi

echo "Filling in the placeholders of deployment.yaml..."
replace_placeholder "IMAGE_URI" "$IMAGE_URI"
replace_placeholder "NAMESPACE" "$NAMESPACE"
replace_placeholder "SPRING_DATASOURCE_URL" "$SPRING_DATASOURCE_URL"
replace_placeholder "REDIS_HOST" "$REDIS_HOST"
replace_placeholder "PAYMENT_API_URL" "$PAYMENT_API_URL"

for manifest in deployment service ingress; do
  echo "Applying ${manifest}.yaml..."
  if ! kubectl apply -f "kubernetes/${manifest}.yaml"; then
    echo "Applying ${manifest}.yaml failed."
    rollback_help
    exit 1
  fi
done

echo "Waiting for the rollout..."
if ! kubectl rollout status "deployment/${APP_NAME}" -n "$NAMESPACE" --timeout=300s; then
  echo "The rollout did not finish."
  rollback_help
  exit 1
fi

kubectl get pods,svc,ingress -n "$NAMESPACE"

INGRESS_HOST=$(kubectl get ingress "${APP_NAME}-ingress" -n "$NAMESPACE" -o jsonpath='{.spec.rules[0].host}' 2>/dev/null || true)
INGRESS_IP=$(kubectl get ingress "${APP_NAME}-ingress" -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
echo ""
echo "Application URL: http://${INGRESS_HOST}"
if [ -n "$INGRESS_IP" ]; then
  echo "Ingress address: ${INGRESS_IP} (point the DNS record of ${INGRESS_HOST} to it)"
else
  echo "The ingress has no address yet. Check again with kubectl get ingress -n ${NAMESPACE}"
fi
echo "Health: http://${INGRESS_HOST}/actuator/health"
echo "Rollback if needed: kubectl rollout undo deployment/${APP_NAME} -n ${NAMESPACE}"
