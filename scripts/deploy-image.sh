#!/bin/bash
# Deploys the pushed ResortsLite image to AWS EKS with kubectl.
# Run from the repository root: ./scripts/deploy-image.sh
set -e
set -o pipefail

APP_NAME="resortslite"
NAMESPACE="resortslite"
DEPLOYMENT_FILE="kubernetes/deployment.yaml"
TEMPLATE_COPY="$(mktemp)"

command -v aws >/dev/null 2>&1 || { echo "ERROR: the AWS CLI is required"; exit 1; }
command -v kubectl >/dev/null 2>&1 || { echo "ERROR: kubectl is required"; exit 1; }

# Keep the template so the placeholders are restored whatever happens
cp "$DEPLOYMENT_FILE" "$TEMPLATE_COPY"
restore_template() {
    cp "$TEMPLATE_COPY" "$DEPLOYMENT_FILE" 2>/dev/null || true
    rm -f "$TEMPLATE_COPY" "$DEPLOYMENT_FILE.bak"
}
trap restore_template EXIT

# Replace {{NAME}} by a value in the deployment manifest (the value is escaped for sed)
replace_placeholder() {
    local name="$1"
    local value="$2"
    local escaped
    escaped=$(printf '%s' "$value" | sed -e 's/[\\|&]/\\&/g')
    sed -i.bak "s|{{${name}}}|${escaped}|g" "$DEPLOYMENT_FILE"
    rm -f "$DEPLOYMENT_FILE.bak"
}

echo "=== Deploy $APP_NAME to AWS EKS ==="
read -r -p "Enter the AWS region (for example us-east-1): " AWS_REGION
read -r -p "Enter the EKS cluster name: " CLUSTER_NAME
read -r -p "Enter the image URI (registry/repository:tag): " IMAGE_URI
if [ -z "$AWS_REGION" ] || [ -z "$CLUSTER_NAME" ] || [ -z "$IMAGE_URI" ]; then
    echo "ERROR: region, cluster name and image URI are required"
    exit 1
fi

read -r -p "Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): " SPRING_DATASOURCE_URL
read -r -p "Enter value for SPRING_DATASOURCE_USERNAME (or press Enter to skip): " SPRING_DATASOURCE_USERNAME
read -r -p "Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): " APP_PAYMENT_ENDPOINT
read -r -p "Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): " APP_INVENTORY_ENDPOINT
read -r -p "Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): " APP_NOTIFICATION_ENDPOINT
read -r -s -p "Enter value for DB_PASSWORD (hidden): " DB_PASSWORD
echo ""
if [ -z "$DB_PASSWORD" ]; then
    echo "ERROR: DB_PASSWORD is required, the application reads it for spring.datasource.password"
    exit 1
fi

echo "Configuring kubectl for cluster $CLUSTER_NAME in $AWS_REGION..."
if ! aws eks update-kubeconfig --region $AWS_REGION --name $CLUSTER_NAME; then
    echo "ERROR: could not configure kubectl, check the region, the cluster name and your IAM permissions"
    exit 1
fi
kubectl cluster-info || exit 1

echo "Filling in the deployment placeholders..."
replace_placeholder "IMAGE_URI" "$IMAGE_URI"
replace_placeholder "NAMESPACE" "$NAMESPACE"
replace_placeholder "SPRING_DATASOURCE_URL" "$SPRING_DATASOURCE_URL"
replace_placeholder "SPRING_DATASOURCE_USERNAME" "$SPRING_DATASOURCE_USERNAME"
replace_placeholder "APP_PAYMENT_ENDPOINT" "$APP_PAYMENT_ENDPOINT"
replace_placeholder "APP_INVENTORY_ENDPOINT" "$APP_INVENTORY_ENDPOINT"
replace_placeholder "APP_NOTIFICATION_ENDPOINT" "$APP_NOTIFICATION_ENDPOINT"

echo "Applying the namespace..."
kubectl apply -f kubernetes/namespace.yaml || { echo "ERROR: namespace apply failed"; exit 1; }

echo "Creating the secret $APP_NAME-secrets..."
kubectl create secret generic $APP_NAME-secrets -n $NAMESPACE --from-literal=DB_PASSWORD="$DB_PASSWORD" --dry-run=client -o yaml | kubectl apply -f - || { echo "ERROR: secret creation failed"; exit 1; }

echo "Applying the deployment, service and ingress..."
kubectl apply -f kubernetes/deployment.yaml || { echo "ERROR: deployment apply failed"; exit 1; }
kubectl apply -f kubernetes/service.yaml || { echo "ERROR: service apply failed"; exit 1; }
kubectl apply -f kubernetes/ingress.yaml || { echo "ERROR: ingress apply failed"; exit 1; }

echo "Waiting for the rollout..."
if ! kubectl rollout status deployment/$APP_NAME -n $NAMESPACE --timeout=300s; then
    echo "ERROR: the rollout did not finish"
    echo "Inspect with  kubectl describe pods -n $NAMESPACE  and  kubectl logs deployment/$APP_NAME -n $NAMESPACE"
    echo "Roll back with  kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
    exit 1
fi

kubectl get pods,svc,ingress -n $NAMESPACE

INGRESS_HOST=$(kubectl get ingress $APP_NAME-ingress -n $NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
if [ -n "$INGRESS_HOST" ]; then
    echo "Application URL: http://$INGRESS_HOST (health: http://$INGRESS_HOST/actuator/health)"
else
    echo "The load balancer address is not ready yet. Run: kubectl get ingress -n $NAMESPACE"
fi

echo "Rollback if needed: kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
echo "Deployment finished"
