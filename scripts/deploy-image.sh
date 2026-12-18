#!/bin/bash
# Deploys the pushed image of test-con-app-db to AWS EKS with kubectl.
# Run from the repository root: ./scripts/deploy-image.sh
set -e
set -o pipefail

APP_NAME="test-con-app-db"
NAMESPACE="test-con-app-db"

command -v aws >/dev/null 2>&1 || { echo "The AWS CLI is required"; exit 1; }
command -v kubectl >/dev/null 2>&1 || { echo "kubectl is required"; exit 1; }

# Escapes a value for the replacement part of a sed command that uses | as delimiter
sed_escape() {
  printf '%s' "$1" | sed -e 's/[\&|]/\\&/g'
}

echo "AWS EKS deployment of $APP_NAME"
read -r -p "Enter the AWS region (for example us-east-1): " AWS_REGION
read -r -p "Enter the EKS cluster name: " CLUSTER_NAME
read -r -p "Enter the image URI (registry, repository and tag): " IMAGE_URI
read -r -p "Enter the EFS file system ID for the data volume (for example fs-0123456789abcdef0): " EFS_FILE_SYSTEM_ID

if [ -z "$AWS_REGION" ] || [ -z "$CLUSTER_NAME" ] || [ -z "$IMAGE_URI" ] || [ -z "$EFS_FILE_SYSTEM_ID" ]; then
  echo "The region, the cluster name, the image URI and the EFS file system ID are required"
  exit 1
fi

# Environment variables of the application; a skipped one keeps the value of application.properties
read -r -p "Enter value for SPRING_PROFILES_ACTIVE (or press Enter to skip): " SPRING_PROFILES_ACTIVE
read -r -p "Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): " SPRING_DATASOURCE_URL
read -r -p "Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): " APP_PAYMENT_ENDPOINT
read -r -p "Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): " APP_INVENTORY_ENDPOINT
read -r -p "Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): " APP_NOTIFICATION_ENDPOINT
SPRING_PROFILES_ACTIVE=${SPRING_PROFILES_ACTIVE:-default}
SPRING_DATASOURCE_URL=${SPRING_DATASOURCE_URL:-jdbc:oracle:thin:@db-prod.resorts-internal.com:1521:ORCL}
APP_PAYMENT_ENDPOINT=${APP_PAYMENT_ENDPOINT:-http://payment-svc.internal:9090/charge}
APP_INVENTORY_ENDPOINT=${APP_INVENTORY_ENDPOINT:-http://inventory-svc.internal:8081/rooms}
APP_NOTIFICATION_ENDPOINT=${APP_NOTIFICATION_ENDPOINT:-http://notify.internal:7070/send}

# Credentials, read without echo
read -r -p "Enter the database user name (DB_USERNAME): " DB_USERNAME
read -r -s -p "Enter the database password (DB_PASSWORD): " DB_PASSWORD
echo
if [ -z "$DB_USERNAME" ] || [ -z "$DB_PASSWORD" ]; then
  echo "DB_USERNAME and DB_PASSWORD are required"
  exit 1
fi

echo "Configuring kubectl for the cluster $CLUSTER_NAME in $AWS_REGION ..."
aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME" || { echo "Could not configure kubectl for the cluster"; exit 1; }
kubectl cluster-info || exit 1

# Work on a copy so that the manifests in the repository keep their placeholders
WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT
cp kubernetes/*.yaml "$WORK_DIR"/

for FILE in "$WORK_DIR"/*.yaml; do
  sed -i.bak 's|{{IMAGE_URI}}|'"$(sed_escape "$IMAGE_URI")"'|g' "$FILE"
  sed -i.bak 's|{{NAMESPACE}}|'"$NAMESPACE"'|g' "$FILE"
  sed -i.bak 's|{{EFS_FILE_SYSTEM_ID}}|'"$(sed_escape "$EFS_FILE_SYSTEM_ID")"'|g' "$FILE"
  sed -i.bak 's|{{SPRING_PROFILES_ACTIVE}}|'"$(sed_escape "$SPRING_PROFILES_ACTIVE")"'|g' "$FILE"
  sed -i.bak 's|{{SPRING_DATASOURCE_URL}}|'"$(sed_escape "$SPRING_DATASOURCE_URL")"'|g' "$FILE"
  sed -i.bak 's|{{APP_PAYMENT_ENDPOINT}}|'"$(sed_escape "$APP_PAYMENT_ENDPOINT")"'|g' "$FILE"
  sed -i.bak 's|{{APP_INVENTORY_ENDPOINT}}|'"$(sed_escape "$APP_INVENTORY_ENDPOINT")"'|g' "$FILE"
  sed -i.bak 's|{{APP_NOTIFICATION_ENDPOINT}}|'"$(sed_escape "$APP_NOTIFICATION_ENDPOINT")"'|g' "$FILE"
  rm -f "$FILE.bak"
done

echo "Applying the namespace ..."
kubectl apply -f "$WORK_DIR/namespace.yaml" || { echo "Could not apply namespace.yaml"; exit 1; }

echo "Creating the Secret $APP_NAME-secrets ..."
kubectl create secret generic "$APP_NAME-secrets" -n "$NAMESPACE" \
  --from-literal=DB_USERNAME="$DB_USERNAME" \
  --from-literal=DB_PASSWORD="$DB_PASSWORD" \
  --dry-run=client -o yaml | kubectl apply -f - || { echo "Could not create the Secret"; exit 1; }

echo "Applying the EFS storage class and the persistent volume claim ..."
kubectl apply -f "$WORK_DIR/storageclass.yaml" || { echo "Could not apply storageclass.yaml"; exit 1; }
kubectl apply -f "$WORK_DIR/pvc.yaml" || { echo "Could not apply pvc.yaml"; exit 1; }

echo "Applying the deployment, the service and the ingress ..."
kubectl apply -f "$WORK_DIR/deployment.yaml" || { echo "Could not apply deployment.yaml"; exit 1; }
kubectl apply -f "$WORK_DIR/service.yaml" || { echo "Could not apply service.yaml"; exit 1; }
kubectl apply -f "$WORK_DIR/ingress.yaml" || { echo "Could not apply ingress.yaml"; exit 1; }

echo "Waiting for the rollout ..."
if ! kubectl rollout status deployment/$APP_NAME -n $NAMESPACE --timeout=300s; then
  echo "The rollout failed. To go back to the previous version run:"
  echo "  kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
  echo "To look into the failure run:"
  echo "  kubectl describe pods -n $NAMESPACE"
  echo "  kubectl logs deployment/$APP_NAME -n $NAMESPACE"
  exit 1
fi

kubectl get pods,svc,ingress -n $NAMESPACE

INGRESS_HOST=$(kubectl get ingress $APP_NAME-ingress -n $NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
if [ -n "$INGRESS_HOST" ]; then
  echo "Application URL: http://$INGRESS_HOST (the rule matches the host $APP_NAME.example.com; send that Host header or point its DNS name at the load balancer)"
else
  echo "The load balancer address is not ready yet; run: kubectl get ingress -n $NAMESPACE"
fi
echo "Deployment finished."
