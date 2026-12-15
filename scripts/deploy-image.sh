#!/bin/bash
set -e
set -o pipefail

# ResdpMono — deploy the pushed image to AWS EKS
#
# The script does not change directory; run it from the repository root.

PROJECT_NAME="resdpmono"
NAMESPACE="$PROJECT_NAME"
SECRET_NAME="$PROJECT_NAME-secrets"
INGRESS_NAME="$PROJECT_NAME-ingress"

echo "AWS EKS Image Deployment - ResdpMono"
echo ""

read -rp "Enter AWS region: " AWS_REGION
[ -n "$AWS_REGION" ] || { echo "AWS region is required"; exit 1; }
read -rp "Enter EKS cluster name: " CLUSTER_NAME
[ -n "$CLUSTER_NAME" ] || { echo "EKS cluster name is required"; exit 1; }
read -rp "Enter image URI (full path with registry and tag): " IMAGE_URI
[ -n "$IMAGE_URI" ] || { echo "Image URI is required"; exit 1; }

echo ""
echo "Configuring kubectl for cluster '$CLUSTER_NAME' in region '$AWS_REGION'..."
aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME" || {
  echo "Failed to update kubeconfig for the EKS cluster"
  exit 1
}

kubectl cluster-info || {
  echo "kubectl could not reach the cluster"
  exit 1
}

echo ""
read -rp "Enter value for DB_URL (or press Enter to skip): " DB_URL
read -rp "Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): " APP_PAYMENT_ENDPOINT
read -rp "Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): " APP_INVENTORY_ENDPOINT
read -rp "Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): " APP_NOTIFICATION_ENDPOINT
read -rsp "Enter value for DB_USERNAME: " DB_USERNAME
echo ""
read -rsp "Enter value for DB_PASSWORD: " DB_PASSWORD
echo ""

[ -n "$DB_USERNAME" ] || { echo "DB_USERNAME is required"; exit 1; }
[ -n "$DB_PASSWORD" ] || { echo "DB_PASSWORD is required"; exit 1; }

echo ""
echo "Replacing placeholders..."
sed -i.bak 's|{{NAMESPACE}}|'"$NAMESPACE"'|g' kubernetes/namespace.yaml
sed -i.bak 's|{{NAMESPACE}}|'"$NAMESPACE"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{NAMESPACE}}|'"$NAMESPACE"'|g' kubernetes/service.yaml
sed -i.bak 's|{{NAMESPACE}}|'"$NAMESPACE"'|g' kubernetes/ingress.yaml
sed -i.bak 's|{{IMAGE_URI}}|'"$IMAGE_URI"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{DB_URL}}|'"$DB_URL"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_PAYMENT_ENDPOINT}}|'"$APP_PAYMENT_ENDPOINT"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_INVENTORY_ENDPOINT}}|'"$APP_INVENTORY_ENDPOINT"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_NOTIFICATION_ENDPOINT}}|'"$APP_NOTIFICATION_ENDPOINT"'|g' kubernetes/deployment.yaml
rm -f kubernetes/*.yaml.bak

echo "Applying namespace..."
kubectl apply -f kubernetes/namespace.yaml || {
  echo "Failed to apply the namespace"
  exit 1
}

echo "Creating secret $SECRET_NAME..."
kubectl create secret generic "$SECRET_NAME" -n "$NAMESPACE" \
  --from-literal=DB_USERNAME="$DB_USERNAME" \
  --from-literal=DB_PASSWORD="$DB_PASSWORD" \
  --dry-run=client -o yaml | kubectl apply -f - || {
    echo "Failed to create the secret"
    exit 1
  }

echo "Applying deployment..."
kubectl apply -f kubernetes/deployment.yaml || {
  echo "Failed to apply the deployment"
  exit 1
}

echo "Applying service..."
kubectl apply -f kubernetes/service.yaml || {
  echo "Failed to apply the service"
  exit 1
}

echo "Applying ingress..."
kubectl apply -f kubernetes/ingress.yaml || {
  echo "Failed to apply the ingress"
  exit 1
}

echo "Waiting for the rollout..."
if ! kubectl rollout status deployment/"$PROJECT_NAME" -n "$NAMESPACE"; then
  echo "Deployment did not become ready"
  echo "Rollback instructions:"
  echo "  kubectl rollout undo deployment/$PROJECT_NAME -n $NAMESPACE"
  echo "  kubectl delete namespace $NAMESPACE"
  exit 1
fi

kubectl get pods,svc,ingress -n "$NAMESPACE"

INGRESS_HOSTNAME=$(kubectl get ingress "$INGRESS_NAME" -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
if [ -n "$INGRESS_HOSTNAME" ]; then
  echo ""
  echo "Application URL: http://$INGRESS_HOSTNAME"
else
  echo ""
  echo "Application ingress host: $PROJECT_NAME.example.com"
  echo "(load balancer is still provisioning)"
fi

echo ""
echo "Done."
