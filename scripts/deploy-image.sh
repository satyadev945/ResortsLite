#!/bin/bash
# Deploys the pushed image to a GKE cluster with kubectl.
# Run from the repository root: ./scripts/deploy-image.sh
set -e
set -o pipefail

APP_NAME="mono-jav-mqqsl-db-er3"
NAMESPACE="mono-jav-mqqsl-db-er3"

echo "=== Deploying $APP_NAME to GCP GKE ==="

for tool in gcloud kubectl; do
    command -v "$tool" >/dev/null 2>&1 || { echo "$tool is required but not installed."; exit 1; }
done
for f in namespace deployment service ingress; do
    [ -f "kubernetes/$f.yaml" ] || { echo "kubernetes/$f.yaml not found. Run this script from the repository root."; exit 1; }
done

# Escapes a value for the replacement part of a sed command that uses | as its delimiter
esc() {
    printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g'
}

read -r -p "Enter the GCP project ID: " GCP_PROJECT
read -r -p "Enter the GCP zone (for example us-central1-a): " GCP_ZONE
read -r -p "Enter the GKE cluster name: " CLUSTER_NAME
read -r -p "Enter the image URI (registry path with tag, from build-push): " IMAGE_URI
if [ -z "$GCP_PROJECT" ] || [ -z "$GCP_ZONE" ] || [ -z "$CLUSTER_NAME" ] || [ -z "$IMAGE_URI" ]; then
    echo "The project ID, the zone, the cluster name and the image URI are required."
    exit 1
fi

read -r -p "Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): " SPRING_DATASOURCE_URL
read -r -p "Enter value for REDIS_HOST (Memorystore IP or host, required): " REDIS_HOST
read -r -p "Enter value for REDIS_PORT (or press Enter to skip, default 6379): " REDIS_PORT
read -r -p "Enter value for PAYMENT_API_URL (or press Enter to skip): " PAYMENT_API_URL
if [ -z "$REDIS_HOST" ]; then
    echo "REDIS_HOST is required: the sessions and the booking cache are stored in Redis."
    exit 1
fi
if [ -z "$REDIS_PORT" ]; then
    REDIS_PORT="6379"
fi

read -r -s -p "Enter value for DB_USERNAME (hidden): " DB_USERNAME
echo ""
read -r -s -p "Enter value for DB_PASSWORD (hidden): " DB_PASSWORD
echo ""
read -r -s -p "Enter value for REDIS_AUTH_TOKEN (hidden, press Enter if the instance has no AUTH): " REDIS_AUTH_TOKEN
echo ""
if [ -z "$DB_USERNAME" ] || [ -z "$DB_PASSWORD" ]; then
    echo "DB_USERNAME and DB_PASSWORD are required."
    exit 1
fi

echo "Configuring kubectl for the cluster $CLUSTER_NAME..."
gcloud container clusters get-credentials "$CLUSTER_NAME" --zone "$GCP_ZONE" --project "$GCP_PROJECT" || {
    echo "Could not get the credentials of the cluster $CLUSTER_NAME. Check gcloud auth login, the project, the zone and the cluster name."
    exit 1
}
kubectl cluster-info || exit 1

# Keep the template: the manifest is restored when the script ends
TEMPLATE_COPY=$(mktemp)
cp kubernetes/deployment.yaml "$TEMPLATE_COPY"
cleanup() {
    cp "$TEMPLATE_COPY" kubernetes/deployment.yaml
    rm -f "$TEMPLATE_COPY" kubernetes/deployment.yaml.bak
}
trap cleanup EXIT

echo "Applying the namespace..."
kubectl apply -f kubernetes/namespace.yaml || { echo "Applying namespace.yaml failed."; exit 1; }

echo "Creating the secret $APP_NAME-secrets..."
kubectl create secret generic "$APP_NAME-secrets" -n "$NAMESPACE" \
    --from-literal=DB_USERNAME="$DB_USERNAME" \
    --from-literal=DB_PASSWORD="$DB_PASSWORD" \
    --from-literal=REDIS_AUTH_TOKEN="$REDIS_AUTH_TOKEN" \
    --dry-run=client -o yaml | kubectl apply -f - || { echo "Creating the secret failed."; exit 1; }

echo "Filling in the placeholders..."
sed -i.bak "s|{{IMAGE_URI}}|$(esc "$IMAGE_URI")|g" kubernetes/deployment.yaml
sed -i.bak "s|{{NAMESPACE}}|$NAMESPACE|g" kubernetes/deployment.yaml
sed -i.bak "s|{{REDIS_HOST}}|$(esc "$REDIS_HOST")|g" kubernetes/deployment.yaml
sed -i.bak "s|{{REDIS_PORT}}|$(esc "$REDIS_PORT")|g" kubernetes/deployment.yaml
if [ -n "$SPRING_DATASOURCE_URL" ]; then
    sed -i.bak "s|{{SPRING_DATASOURCE_URL}}|$(esc "$SPRING_DATASOURCE_URL")|g" kubernetes/deployment.yaml
else
    # skipped: the application keeps the url of its own configuration
    sed -i.bak '/- name: SPRING_DATASOURCE_URL$/{N;d;}' kubernetes/deployment.yaml
fi
if [ -n "$PAYMENT_API_URL" ]; then
    sed -i.bak "s|{{PAYMENT_API_URL}}|$(esc "$PAYMENT_API_URL")|g" kubernetes/deployment.yaml
else
    sed -i.bak '/- name: PAYMENT_API_URL$/{N;d;}' kubernetes/deployment.yaml
fi
rm -f kubernetes/deployment.yaml.bak

echo "Applying the deployment, the service and the ingress..."
kubectl apply -f kubernetes/deployment.yaml || { echo "Applying deployment.yaml failed."; exit 1; }
kubectl apply -f kubernetes/service.yaml || { echo "Applying service.yaml failed."; exit 1; }
kubectl apply -f kubernetes/ingress.yaml || { echo "Applying ingress.yaml failed."; exit 1; }

echo "Waiting for the rollout..."
if ! kubectl rollout status deployment/$APP_NAME -n $NAMESPACE --timeout=300s; then
    echo "The rollout failed. To go back to the previous version run"
    echo "  kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
    echo "To look into it run"
    echo "  kubectl describe pods -n $NAMESPACE"
    echo "  kubectl logs deployment/$APP_NAME -n $NAMESPACE"
    exit 1
fi

kubectl get pods,svc,ingress -n "$NAMESPACE"

INGRESS_IP=$(kubectl get ingress "$APP_NAME-ingress" -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
if [ -n "$INGRESS_IP" ]; then
    echo "The application answers at http://$INGRESS_IP/ (host header $APP_NAME.example.com)"
else
    echo "The ingress has no address yet. GKE needs a few minutes; check with"
    echo "  kubectl get ingress $APP_NAME-ingress -n $NAMESPACE"
fi
echo "Rollback if needed: kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
echo "Deployment finished."
