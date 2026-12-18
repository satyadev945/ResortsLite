#!/bin/bash
set -e
set -o pipefail

PROJECT_NAME="resortslite"
NAMESPACE="$PROJECT_NAME"
M="kubernetes"

echo "=== Deploy image to AWS EKS: $PROJECT_NAME ==="

read -p "Enter AWS region (default: us-east-1): " AWS_REGION
AWS_REGION="${AWS_REGION:-us-east-1}"
read -p "Enter EKS cluster name: " CLUSTER_NAME
if [ -z "$CLUSTER_NAME" ]; then
    echo "Error: the EKS cluster name is required"
    exit 1
fi
read -p "Enter image URI (full path with registry and tag): " IMAGE_URI
if [ -z "$IMAGE_URI" ]; then
    echo "Error: the image URI is required"
    exit 1
fi

echo ""
echo "Enter the values for the application's external dependencies (press Enter to keep the current application.properties value):"
read -p "Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): " SPRING_DATASOURCE_URL
SPRING_DATASOURCE_URL="${SPRING_DATASOURCE_URL:-jdbc:oracle:thin:@db-prod.resorts-internal.com:1521:ORCL}"
read -p "Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): " APP_PAYMENT_ENDPOINT
APP_PAYMENT_ENDPOINT="${APP_PAYMENT_ENDPOINT:-http://payment-svc.internal:9090/charge}"
read -p "Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): " APP_INVENTORY_ENDPOINT
APP_INVENTORY_ENDPOINT="${APP_INVENTORY_ENDPOINT:-http://inventory-svc.internal:8081/rooms}"
read -p "Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): " APP_NOTIFICATION_ENDPOINT
APP_NOTIFICATION_ENDPOINT="${APP_NOTIFICATION_ENDPOINT:-http://notify.internal:7070/send}"

read -sp "Enter value for DB_PASSWORD (required): " DB_PASSWORD
echo
if [ -z "$DB_PASSWORD" ]; then
    echo "Error: the DB_PASSWORD credential is required"
    exit 1
fi

for V in IMAGE_URI SPRING_DATASOURCE_URL APP_PAYMENT_ENDPOINT APP_INVENTORY_ENDPOINT APP_NOTIFICATION_ENDPOINT; do
    if [[ "${!V}" == *"|"* ]]; then
        echo "Error: $V must not contain a pipe character"
        exit 1
    fi
done

echo ""
echo "Configuring kubectl for the EKS cluster..."
if ! aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME"; then
    echo "Error: failed to configure kubectl for the EKS cluster"
    exit 1
fi
if ! kubectl cluster-info; then
    echo "Error: kubectl cluster check failed"
    exit 1
fi

echo "Replacing placeholders in the manifests..."
sed -i.bak "s|{{IMAGE_URI}}|$IMAGE_URI|g" "$M/deployment.yaml"
rm -f "$M/deployment.yaml.bak"
sed -i.bak "s|{{NAMESPACE}}|$NAMESPACE|g" "$M/deployment.yaml" "$M/service.yaml" "$M/ingress.yaml"
rm -f "$M/deployment.yaml.bak" "$M/service.yaml.bak" "$M/ingress.yaml.bak"
sed -i.bak "s|{{SPRING_DATASOURCE_URL}}|$SPRING_DATASOURCE_URL|g" "$M/deployment.yaml"
rm -f "$M/deployment.yaml.bak"
sed -i.bak "s|{{APP_PAYMENT_ENDPOINT}}|$APP_PAYMENT_ENDPOINT|g" "$M/deployment.yaml"
rm -f "$M/deployment.yaml.bak"
sed -i.bak "s|{{APP_INVENTORY_ENDPOINT}}|$APP_INVENTORY_ENDPOINT|g" "$M/deployment.yaml"
rm -f "$M/deployment.yaml.bak"
sed -i.bak "s|{{APP_NOTIFICATION_ENDPOINT}}|$APP_NOTIFICATION_ENDPOINT|g" "$M/deployment.yaml"
rm -f "$M/deployment.yaml.bak"

echo "Applying namespace..."
if ! kubectl apply -f "$M/namespace.yaml"; then
    echo "Error: failed to apply namespace.yaml"
    exit 1
fi

echo "Applying the credentials Secret..."
if ! kubectl create secret generic "$PROJECT_NAME-secrets" -n "$NAMESPACE" --from-literal="DB_PASSWORD=$DB_PASSWORD" --dry-run=client -o yaml | kubectl apply -f -; then
    echo "Error: failed to create the secrets for $PROJECT_NAME"
    exit 1
fi

echo "Applying the deployment..."
if ! kubectl apply -f "$M/deployment.yaml"; then
    echo "Error: failed to apply deployment.yaml"
    exit 1
fi

echo "Applying the service..."
if ! kubectl apply -f "$M/service.yaml"; then
    echo "Error: failed to apply service.yaml"
    exit 1
fi

echo "Applying the ingress..."
if ! kubectl apply -f "$M/ingress.yaml"; then
    echo "Error: failed to apply ingress.yaml"
    exit 1
fi

echo "Waiting for the rollout..."
if ! kubectl rollout status deployment/"$PROJECT_NAME" -n "$NAMESPACE"; then
    echo ""
    echo "Deployment did not become ready. To roll back:"
    echo "  kubectl rollout undo deployment/$PROJECT_NAME -n $NAMESPACE"
    echo "  kubectl rollout status deployment/$PROJECT_NAME -n $NAMESPACE"
    exit 1
fi

kubectl get pods,svc,ingress -n "$NAMESPACE"

INGRESS_HOST=$(kubectl get ingress "$PROJECT_NAME-ingress" -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
echo ""
if [ -n "$INGRESS_HOST" ]; then
    echo "Application host: $INGRESS_HOST"
    echo "Application URL: http://$INGRESS_HOST/"
else
    echo "Ingress host is still pending - the ALB controller may still be provisioning."
    echo "Check: kubectl get ingress $PROJECT_NAME-ingress -n $NAMESPACE"
fi
