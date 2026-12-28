#!/bin/bash
set -e
set -o pipefail

# Deploys the pushed image of m-mono-jv-mqs to AWS EKS with kubectl.
# Run from the repository root: ./scripts/deploy-image.sh

APP_NAME="m-mono-jv-mqs"
NAMESPACE="m-mono-jv-mqs"
DEPLOYMENT_FILE="kubernetes/deployment.yaml"
DEPLOYMENT_BACKUP="$(mktemp)"

for tool in aws kubectl; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "Error: $tool is required but was not found in PATH."
        exit 1
    fi
done

cp "$DEPLOYMENT_FILE" "$DEPLOYMENT_BACKUP"
# deployment.yaml is filled in place: put the template back when the script ends
restore_template() {
    cp "$DEPLOYMENT_BACKUP" "$DEPLOYMENT_FILE"
    rm -f "$DEPLOYMENT_BACKUP" "$DEPLOYMENT_FILE.bak"
}
trap restore_template EXIT

echo "=== Deploy $APP_NAME to AWS EKS ==="
read -r -p "Enter the AWS region (for example us-east-1): " AWS_REGION
read -r -p "Enter the EKS cluster name: " CLUSTER_NAME
read -r -p "Enter the image URI (registry/repository:tag): " IMAGE_URI

if [ -z "$AWS_REGION" ] || [ -z "$CLUSTER_NAME" ] || [ -z "$IMAGE_URI" ]; then
    echo "Error: the region, the cluster name and the image URI are required."
    exit 1
fi

# Defaults are the values of application.properties (no credential among them)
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
echo ""
if [ -z "$DB_PASSWORD" ]; then
    echo "Error: DB_PASSWORD is required."
    exit 1
fi

SPRING_DATASOURCE_URL=${SPRING_DATASOURCE_URL:-$DEFAULT_SPRING_DATASOURCE_URL}
SPRING_DATASOURCE_USERNAME=${SPRING_DATASOURCE_USERNAME:-$DEFAULT_SPRING_DATASOURCE_USERNAME}
APP_PAYMENT_ENDPOINT=${APP_PAYMENT_ENDPOINT:-$DEFAULT_APP_PAYMENT_ENDPOINT}
APP_INVENTORY_ENDPOINT=${APP_INVENTORY_ENDPOINT:-$DEFAULT_APP_INVENTORY_ENDPOINT}
APP_NOTIFICATION_ENDPOINT=${APP_NOTIFICATION_ENDPOINT:-$DEFAULT_APP_NOTIFICATION_ENDPOINT}

rollback_help() {
    echo ""
    echo "Deployment failed. To roll back:"
    echo "  kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
    echo "  kubectl rollout status deployment/$APP_NAME -n $NAMESPACE"
    echo "To inspect: kubectl describe pods -n $NAMESPACE ; kubectl logs deployment/$APP_NAME -n $NAMESPACE"
}

# Replaces a {{PLACEHOLDER}} of deployment.yaml with a value (sed with a pipe delimiter)
replace_placeholder() {
    local escaped
    escaped=$(printf '%s' "$2" | sed -e 's/[\\&|]/\\&/g')
    sed -i.bak "s|{{$1}}|$escaped|g" "$DEPLOYMENT_FILE"
    rm -f "$DEPLOYMENT_FILE.bak"
}

echo "Configuring kubectl for cluster $CLUSTER_NAME ..."
if ! aws eks update-kubeconfig --region $AWS_REGION --name $CLUSTER_NAME; then
    echo "Error: could not configure kubectl (check the region, the cluster name and your IAM permissions)."
    exit 1
fi

kubectl cluster-info || exit 1

echo "Applying namespace ..."
kubectl apply -f kubernetes/namespace.yaml || { rollback_help; exit 1; }

echo "Creating the Secret $APP_NAME-secrets ..."
kubectl create secret generic $APP_NAME-secrets -n $NAMESPACE --from-literal=DB_PASSWORD="$DB_PASSWORD" --dry-run=client -o yaml | kubectl apply -f - || { rollback_help; exit 1; }

echo "Applying the ConfigMap ..."
kubectl apply -f kubernetes/configmap.yaml || { rollback_help; exit 1; }

echo "Filling in the placeholders of $DEPLOYMENT_FILE ..."
replace_placeholder IMAGE_URI "$IMAGE_URI"
replace_placeholder SPRING_DATASOURCE_URL "$SPRING_DATASOURCE_URL"
replace_placeholder SPRING_DATASOURCE_USERNAME "$SPRING_DATASOURCE_USERNAME"
replace_placeholder APP_PAYMENT_ENDPOINT "$APP_PAYMENT_ENDPOINT"
replace_placeholder APP_INVENTORY_ENDPOINT "$APP_INVENTORY_ENDPOINT"
replace_placeholder APP_NOTIFICATION_ENDPOINT "$APP_NOTIFICATION_ENDPOINT"

echo "Applying deployment, service and ingress ..."
kubectl apply -f kubernetes/deployment.yaml || { rollback_help; exit 1; }
kubectl apply -f kubernetes/service.yaml || { rollback_help; exit 1; }
kubectl apply -f kubernetes/ingress.yaml || { rollback_help; exit 1; }

echo "Waiting for the rollout ..."
if ! kubectl rollout status deployment/$APP_NAME -n $NAMESPACE --timeout=300s; then
    rollback_help
    exit 1
fi

echo ""
kubectl get pods,svc,ingress -n $NAMESPACE

INGRESS_HOST=$(kubectl get ingress $APP_NAME-ingress -n $NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
if [ -n "$INGRESS_HOST" ]; then
    echo "Application URL: http://$INGRESS_HOST"
else
    echo "The load balancer address is not ready yet. Check later with: kubectl get ingress -n $NAMESPACE"
fi
echo "Health endpoint: /actuator/health"
echo "Rollback if needed: kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
