#!/bin/bash
# Deploys the resmo image to AWS EKS with kubectl.
# Run from the repository root: ./scripts/deploy-image.sh
set -e
set -o pipefail

APP_NAME="resmo"
NAMESPACE="resmo"

for tool in aws kubectl; do
    command -v "$tool" >/dev/null 2>&1 || { echo "ERROR: $tool is required but not installed"; exit 1; }
done

# The manifests hold {{PLACEHOLDERS}}: keep a copy of the templates and restore them on exit
TEMPLATE_DIR=$(mktemp -d)
cp kubernetes/deployment.yaml "$TEMPLATE_DIR/deployment.yaml"
cp kubernetes/ingress.yaml "$TEMPLATE_DIR/ingress.yaml"
restore_templates() {
    cp "$TEMPLATE_DIR/deployment.yaml" kubernetes/deployment.yaml
    cp "$TEMPLATE_DIR/ingress.yaml" kubernetes/ingress.yaml
    rm -f kubernetes/*.bak
    rm -rf "$TEMPLATE_DIR"
}
trap restore_templates EXIT

# Escapes a value for the replacement part of a sed command that uses | as delimiter
sed_escape() {
    printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g'
}

echo "=== Deploying $APP_NAME to AWS EKS ==="
read -r -p "Enter AWS region (for example us-east-1): " AWS_REGION
read -r -p "Enter EKS cluster name: " CLUSTER_NAME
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
read -r -s -p "Enter value for DB_PASSWORD (credential, not shown): " DB_PASSWORD
echo

# A skipped value keeps the endpoint the application configuration already names
SPRING_DATASOURCE_URL=${SPRING_DATASOURCE_URL:-jdbc:oracle:thin:@db-prod.resorts-internal.com:1521:ORCL}
SPRING_DATASOURCE_USERNAME=${SPRING_DATASOURCE_USERNAME:-admin}
APP_PAYMENT_ENDPOINT=${APP_PAYMENT_ENDPOINT:-http://payment-svc.internal:9090/charge}
APP_INVENTORY_ENDPOINT=${APP_INVENTORY_ENDPOINT:-http://inventory-svc.internal:8081/rooms}
APP_NOTIFICATION_ENDPOINT=${APP_NOTIFICATION_ENDPOINT:-http://notify.internal:7070/send}
if [ -z "$DB_PASSWORD" ]; then
    echo "ERROR: DB_PASSWORD is required"
    exit 1
fi

echo "Configuring kubectl for cluster $CLUSTER_NAME in $AWS_REGION ..."
aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME" || { echo "ERROR: aws eks update-kubeconfig failed"; exit 1; }
kubectl cluster-info || exit 1

echo "Applying the namespace and the path ConfigMap ..."
kubectl apply -f kubernetes/namespace.yaml || { echo "ERROR: namespace could not be applied"; exit 1; }
kubectl apply -f kubernetes/configmap.yaml || { echo "ERROR: ConfigMap could not be applied"; exit 1; }

echo "Creating the Secret $APP_NAME-secrets ..."
kubectl create secret generic "$APP_NAME-secrets" -n "$NAMESPACE" \
    --from-literal=DB_PASSWORD="$DB_PASSWORD" \
    --dry-run=client -o yaml | kubectl apply -f - || { echo "ERROR: the Secret could not be applied"; exit 1; }

echo "Filling in the placeholders ..."
sed -i.bak 's|{{IMAGE_URI}}|'"$(sed_escape "$IMAGE_URI")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{NAMESPACE}}|'"$(sed_escape "$NAMESPACE")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{SPRING_DATASOURCE_URL}}|'"$(sed_escape "$SPRING_DATASOURCE_URL")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{SPRING_DATASOURCE_USERNAME}}|'"$(sed_escape "$SPRING_DATASOURCE_USERNAME")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_PAYMENT_ENDPOINT}}|'"$(sed_escape "$APP_PAYMENT_ENDPOINT")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_INVENTORY_ENDPOINT}}|'"$(sed_escape "$APP_INVENTORY_ENDPOINT")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_NOTIFICATION_ENDPOINT}}|'"$(sed_escape "$APP_NOTIFICATION_ENDPOINT")"'|g' kubernetes/deployment.yaml
rm -f kubernetes/deployment.yaml.bak

echo "Applying the manifests ..."
kubectl apply -f kubernetes/deployment.yaml || { echo "ERROR: deployment.yaml could not be applied"; exit 1; }
kubectl apply -f kubernetes/service.yaml || { echo "ERROR: service.yaml could not be applied"; exit 1; }
kubectl apply -f kubernetes/ingress.yaml || { echo "ERROR: ingress.yaml could not be applied"; exit 1; }

echo "Waiting for the rollout ..."
if ! kubectl rollout status deployment/"$APP_NAME" -n "$NAMESPACE" --timeout=600s; then
    echo "ERROR: the rollout did not finish."
    echo "Rollback: kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
    echo "Inspect:  kubectl describe pods -n $NAMESPACE ; kubectl logs deployment/$APP_NAME -n $NAMESPACE"
    exit 1
fi

kubectl get pods,svc,ingress -n "$NAMESPACE"

INGRESS_HOST=$(kubectl get ingress "$APP_NAME-ingress" -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
if [ -n "$INGRESS_HOST" ]; then
    echo "Application URL: http://$INGRESS_HOST (send the Host header $APP_NAME.example.com, or point that name's DNS to this address)"
else
    echo "The load balancer address is not ready yet. Check later with: kubectl get ingress -n $NAMESPACE"
fi

echo "Rollback if needed: kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
