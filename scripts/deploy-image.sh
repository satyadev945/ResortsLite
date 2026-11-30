#!/bin/bash
# Deploys the pushed image of Mono-Jav-Mqqsl-db-3 to AWS EKS with kubectl.
# Run from the repository root: ./scripts/deploy-image.sh
set -e
set -o pipefail

APP_NAME="mono-jav-mqqsl-db-3"
NAMESPACE="mono-jav-mqqsl-db-3"
SECRET_NAME="mono-jav-mqqsl-db-3-secrets"
DEPLOYMENT_FILE="kubernetes/deployment.yaml"

command -v aws >/dev/null 2>&1 || { echo "ERROR: the AWS CLI is not installed"; exit 1; }
command -v kubectl >/dev/null 2>&1 || { echo "ERROR: kubectl is not installed"; exit 1; }

# Keep the template of deployment.yaml: the placeholders are replaced in it for the apply only
cp "$DEPLOYMENT_FILE" "$DEPLOYMENT_FILE.orig"
cleanup() {
    if [ -f "$DEPLOYMENT_FILE.orig" ]; then
        mv -f "$DEPLOYMENT_FILE.orig" "$DEPLOYMENT_FILE"
    fi
    rm -f "$DEPLOYMENT_FILE.bak"
}
trap cleanup EXIT

# Escapes the characters that are special in a sed replacement with the | delimiter
escape_sed() {
    printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g'
}

replace_placeholder() {
    local name="$1"
    local value
    value=$(escape_sed "$2")
    sed -i.bak "s|{{$name}}|$value|g" "$DEPLOYMENT_FILE"
    rm -f "$DEPLOYMENT_FILE.bak"
}

echo "=== Deploy $APP_NAME to AWS EKS ==="
read -r -p "Enter the AWS region (for example us-east-1): " AWS_REGION
read -r -p "Enter the EKS cluster name: " CLUSTER_NAME
read -r -p "Enter the image URI (registry/repository:tag): " IMAGE_URI
if [ -z "$AWS_REGION" ] || [ -z "$CLUSTER_NAME" ] || [ -z "$IMAGE_URI" ]; then
    echo "ERROR: the region, the cluster name and the image URI are required"
    exit 1
fi

DEFAULT_DB_URL='jdbc:sqlserver://db-prod.resorts-internal.com:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true'
DEFAULT_PAYMENT_URL='http://payment-svc.internal:9090/payments/charge'

read -r -p "Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): " SPRING_DATASOURCE_URL
SPRING_DATASOURCE_URL=${SPRING_DATASOURCE_URL:-$DEFAULT_DB_URL}
read -r -p "Enter value for DB_USERNAME (or press Enter to skip): " DB_USERNAME
DB_USERNAME=${DB_USERNAME:-admin}
read -r -p "Enter value for REDIS_HOST, the ElastiCache endpoint (required): " REDIS_HOST
if [ -z "$REDIS_HOST" ]; then
    echo "ERROR: REDIS_HOST is required, the sessions and the cache are stored in Redis"
    exit 1
fi
read -r -p "Enter value for REDIS_PORT (or press Enter to skip): " REDIS_PORT
REDIS_PORT=${REDIS_PORT:-6379}
read -r -p "Enter value for REDIS_SSL, true or false (or press Enter to skip): " REDIS_SSL
REDIS_SSL=${REDIS_SSL:-false}
read -r -p "Enter value for PAYMENT_API_URL (or press Enter to skip): " PAYMENT_API_URL
PAYMENT_API_URL=${PAYMENT_API_URL:-$DEFAULT_PAYMENT_URL}

read -r -s -p "Enter the value of the credential DB_PASSWORD (not shown): " DB_PASSWORD
echo ""
if [ -z "$DB_PASSWORD" ]; then
    echo "ERROR: DB_PASSWORD is required"
    exit 1
fi
read -r -s -p "Enter the value of the credential REDIS_PASSWORD (not shown, Enter for none): " REDIS_PASSWORD
echo ""

echo "Configuring kubectl for the cluster $CLUSTER_NAME ..."
aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME" || { echo "ERROR: aws eks update-kubeconfig failed"; exit 1; }
kubectl cluster-info || exit 1

echo "Applying the namespace ..."
kubectl apply -f kubernetes/namespace.yaml || { echo "ERROR: the namespace could not be applied"; exit 1; }

echo "Creating the Secret $SECRET_NAME ..."
kubectl create secret generic "$SECRET_NAME" -n "$NAMESPACE" \
    --from-literal=DB_PASSWORD="$DB_PASSWORD" \
    --from-literal=REDIS_PASSWORD="$REDIS_PASSWORD" \
    --dry-run=client -o yaml | kubectl apply -f - || { echo "ERROR: the Secret could not be applied"; exit 1; }

echo "Filling in the placeholders of $DEPLOYMENT_FILE ..."
replace_placeholder "IMAGE_URI" "$IMAGE_URI"
replace_placeholder "NAMESPACE" "$NAMESPACE"
replace_placeholder "SPRING_DATASOURCE_URL" "$SPRING_DATASOURCE_URL"
replace_placeholder "DB_USERNAME" "$DB_USERNAME"
replace_placeholder "REDIS_HOST" "$REDIS_HOST"
replace_placeholder "REDIS_PORT" "$REDIS_PORT"
replace_placeholder "REDIS_SSL" "$REDIS_SSL"
replace_placeholder "PAYMENT_API_URL" "$PAYMENT_API_URL"

echo "Applying the deployment, the service and the ingress ..."
kubectl apply -f "$DEPLOYMENT_FILE" || { echo "ERROR: the deployment could not be applied"; exit 1; }
kubectl apply -f kubernetes/service.yaml || { echo "ERROR: the service could not be applied"; exit 1; }
kubectl apply -f kubernetes/ingress.yaml || { echo "ERROR: the ingress could not be applied"; exit 1; }

echo "Waiting for the rollout ..."
if ! kubectl rollout status deployment/$APP_NAME -n $NAMESPACE --timeout=300s; then
    echo "ERROR: the rollout failed. Roll back with"
    echo "  kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
    echo "and inspect with"
    echo "  kubectl describe pods -n $NAMESPACE"
    echo "  kubectl logs deployment/$APP_NAME -n $NAMESPACE"
    exit 1
fi

kubectl get pods,svc,ingress -n $NAMESPACE

INGRESS_HOST=$(kubectl get ingress ${APP_NAME}-ingress -n $NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
if [ -n "$INGRESS_HOST" ]; then
    echo "The application is available at http://$INGRESS_HOST/ (health: http://$INGRESS_HOST/actuator/health)"
else
    echo "The load balancer address is not ready yet. Check it with: kubectl get ingress -n $NAMESPACE"
fi

echo "Rollback if needed: kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
