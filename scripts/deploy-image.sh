#!/bin/bash
# Deploys the pushed image to GKE with kubectl.
# Run from the repository root: ./scripts/deploy-image.sh
set -e
set -o pipefail

APP_NAME="mono-jav-mqqsl-db-e1"
NAMESPACE="mono-jav-mqqsl-db-e1"
DEPLOYMENT_FILE="kubernetes/deployment.yaml"

echo "=== Deployment of $APP_NAME to GCP GKE ==="

for tool in gcloud kubectl; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "ERROR: $tool is not installed or not in the PATH"
    exit 1
  fi
done

read -r -p "Enter the GCP project ID: " GCP_PROJECT
read -r -p "Enter the GKE cluster zone (for example us-central1-a): " GCP_ZONE
read -r -p "Enter the GKE cluster name: " CLUSTER_NAME
read -r -p "Enter the image URI (registry path with tag): " IMAGE_URI
if [ -z "$GCP_PROJECT" ] || [ -z "$GCP_ZONE" ] || [ -z "$CLUSTER_NAME" ] || [ -z "$IMAGE_URI" ]; then
  echo "ERROR: project ID, zone, cluster name and image URI are required"
  exit 1
fi

read -r -p "Enter value for REDIS_HOST (or press Enter to skip): " REDIS_HOST
read -r -p "Enter value for REDIS_PORT (or press Enter to skip): " REDIS_PORT
read -r -p "Enter value for PAYMENT_API_URL (or press Enter to skip): " PAYMENT_API_URL
read -r -s -p "Enter value for REDIS_PASSWORD, the Redis AUTH string (or press Enter to skip): " REDIS_PASSWORD
echo ""

# Defaults for skipped values, the same as the application's own
REDIS_HOST="${REDIS_HOST:-localhost}"
REDIS_PORT="${REDIS_PORT:-6379}"
PAYMENT_API_URL="${PAYMENT_API_URL:-http://payment-svc:9090/payments/charge}"

# Keep a copy of the template: the placeholders are replaced in place
TEMPLATE_COPY="$(mktemp)"
cp "$DEPLOYMENT_FILE" "$TEMPLATE_COPY"
restore_template() {
  cp "$TEMPLATE_COPY" "$DEPLOYMENT_FILE"
  rm -f "$TEMPLATE_COPY" "$DEPLOYMENT_FILE.bak"
}
trap restore_template EXIT

rollback_help() {
  echo "Deployment failed. To roll back, run"
  echo "  kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
  echo "To inspect, run"
  echo "  kubectl describe pods -n $NAMESPACE"
  echo "  kubectl logs deployment/$APP_NAME -n $NAMESPACE"
}
trap 'rollback_help' ERR

echo "Configuring kubectl for the cluster"
gcloud container clusters get-credentials $CLUSTER_NAME --zone $GCP_ZONE --project $GCP_PROJECT || {
  echo "ERROR: could not get the credentials of cluster $CLUSTER_NAME"
  exit 1
}
kubectl cluster-info || exit 1

echo "Applying the namespace"
kubectl apply -f kubernetes/namespace.yaml || { echo "ERROR: namespace apply failed"; exit 1; }

echo "Creating the secret $APP_NAME-secrets"
kubectl create secret generic "$APP_NAME-secrets" -n "$NAMESPACE" \
  --from-literal=redis-password="$REDIS_PASSWORD" \
  --dry-run=client -o yaml | kubectl apply -f - || { echo "ERROR: secret creation failed"; exit 1; }

echo "Replacing the placeholders in $DEPLOYMENT_FILE"
sed -i.bak 's|{{IMAGE_URI}}|'"$IMAGE_URI"'|g' "$DEPLOYMENT_FILE"
sed -i.bak 's|{{REDIS_HOST}}|'"$REDIS_HOST"'|g' "$DEPLOYMENT_FILE"
sed -i.bak 's|{{REDIS_PORT}}|'"$REDIS_PORT"'|g' "$DEPLOYMENT_FILE"
sed -i.bak 's|{{PAYMENT_API_URL}}|'"$PAYMENT_API_URL"'|g' "$DEPLOYMENT_FILE"
rm -f "$DEPLOYMENT_FILE.bak"

echo "Applying the deployment, service and ingress"
kubectl apply -f "$DEPLOYMENT_FILE" || { echo "ERROR: deployment apply failed"; exit 1; }
kubectl apply -f kubernetes/service.yaml || { echo "ERROR: service apply failed"; exit 1; }
kubectl apply -f kubernetes/ingress.yaml || { echo "ERROR: ingress apply failed"; exit 1; }

echo "Waiting for the rollout"
kubectl rollout status deployment/$APP_NAME -n $NAMESPACE --timeout=300s || {
  echo "ERROR: rollout did not finish"
  exit 1
}

kubectl get pods,svc,ingress -n $NAMESPACE

INGRESS_IP=$(kubectl get ingress $APP_NAME-ingress -n $NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
if [ -n "$INGRESS_IP" ]; then
  echo "Application URL: http://$INGRESS_IP (send the Host header $APP_NAME.example.com)"
else
  echo "The ingress has no address yet; GKE takes a few minutes. Check with"
  echo "  kubectl get ingress -n $NAMESPACE"
fi

trap - ERR
echo "To roll back later, run"
echo "  kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
