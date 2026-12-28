#!/bin/bash
# Deploy the pushed image to AWS EKS. Run from the repository root: ./scripts/deploy-image.sh
set -e
set -o pipefail

APP_NAME="m-mono-jv-mqs-2"
NAMESPACE="m-mono-jv-mqs-2"
SECRET_NAME="${APP_NAME}-secrets"

for tool in aws kubectl sed; do
  command -v "$tool" >/dev/null 2>&1 || { echo "ERROR: $tool is not installed or not in PATH"; exit 1; }
done

# The manifests are templates: keep a copy and restore it when the script ends
BACKUP_DIR=$(mktemp -d)
cp kubernetes/deployment.yaml "$BACKUP_DIR/deployment.yaml"
cp kubernetes/ingress.yaml "$BACKUP_DIR/ingress.yaml"
restore_templates() {
  cp "$BACKUP_DIR/deployment.yaml" kubernetes/deployment.yaml
  cp "$BACKUP_DIR/ingress.yaml" kubernetes/ingress.yaml
  rm -f kubernetes/*.bak
  rm -rf "$BACKUP_DIR"
}
trap restore_templates EXIT

read -r -p "Enter AWS region (e.g. us-east-1): " AWS_REGION
read -r -p "Enter EKS cluster name: " CLUSTER_NAME
read -r -p "Enter the image URI (registry/repository:tag): " IMAGE_URI
if [ -z "$AWS_REGION" ] || [ -z "$CLUSTER_NAME" ] || [ -z "$IMAGE_URI" ]; then
  echo "ERROR: region, cluster name and image URI are required"
  exit 1
fi

echo "Application settings (press Enter to keep the application's built-in default)"
read -r -p "Enter value for SPRING_PROFILES_ACTIVE (or press Enter to skip): " SPRING_PROFILES_ACTIVE
read -r -p "Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): " SPRING_DATASOURCE_URL
read -r -p "Enter value for SPRING_DATASOURCE_USERNAME (or press Enter to skip): " SPRING_DATASOURCE_USERNAME
read -r -p "Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): " APP_PAYMENT_ENDPOINT
read -r -p "Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): " APP_INVENTORY_ENDPOINT
read -r -p "Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): " APP_NOTIFICATION_ENDPOINT
read -r -s -p "Enter value for DB_PASSWORD (hidden): " DB_PASSWORD
echo
if [ -z "$DB_PASSWORD" ]; then
  echo "ERROR: DB_PASSWORD is required"
  exit 1
fi

# Defaults used when a value is skipped (the application's non-secret configuration)
SPRING_PROFILES_ACTIVE=${SPRING_PROFILES_ACTIVE:-prod}
SPRING_DATASOURCE_URL=${SPRING_DATASOURCE_URL:-"jdbc:sqlserver://db-prod.resorts-internal.com:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true"}
SPRING_DATASOURCE_USERNAME=${SPRING_DATASOURCE_USERNAME:-admin}
APP_PAYMENT_ENDPOINT=${APP_PAYMENT_ENDPOINT:-"http://payment-svc.internal:9090/charge"}
APP_INVENTORY_ENDPOINT=${APP_INVENTORY_ENDPOINT:-"http://inventory-svc.internal:8081/rooms"}
APP_NOTIFICATION_ENDPOINT=${APP_NOTIFICATION_ENDPOINT:-"http://notify.internal:7070/send"}

escape_sed() {
  printf '%s' "$1" | sed 's/[&|\\]/\\&/g'
}

echo "Configuring kubectl for cluster $CLUSTER_NAME in $AWS_REGION ..."
if ! aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME"; then
  echo "ERROR: could not configure kubectl (check the AWS credentials, region and cluster name)"
  exit 1
fi
kubectl cluster-info || exit 1

echo "Applying the namespace ..."
kubectl apply -f kubernetes/namespace.yaml || { echo "ERROR: namespace apply failed"; exit 1; }

echo "Creating the Secret ${SECRET_NAME} ..."
kubectl create secret generic "$SECRET_NAME" -n "$NAMESPACE" \
  --from-literal=DB_PASSWORD="$DB_PASSWORD" \
  --dry-run=client -o yaml | kubectl apply -f - || { echo "ERROR: secret creation failed"; exit 1; }

echo "Filling in the deployment placeholders ..."
sed -i.bak 's|{{IMAGE_URI}}|'"$(escape_sed "$IMAGE_URI")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{NAMESPACE}}|'"$NAMESPACE"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{SPRING_PROFILES_ACTIVE}}|'"$(escape_sed "$SPRING_PROFILES_ACTIVE")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{SPRING_DATASOURCE_URL}}|'"$(escape_sed "$SPRING_DATASOURCE_URL")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{SPRING_DATASOURCE_USERNAME}}|'"$(escape_sed "$SPRING_DATASOURCE_USERNAME")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_PAYMENT_ENDPOINT}}|'"$(escape_sed "$APP_PAYMENT_ENDPOINT")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_INVENTORY_ENDPOINT}}|'"$(escape_sed "$APP_INVENTORY_ENDPOINT")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_NOTIFICATION_ENDPOINT}}|'"$(escape_sed "$APP_NOTIFICATION_ENDPOINT")"'|g' kubernetes/deployment.yaml
rm -f kubernetes/deployment.yaml.bak

echo "Applying deployment, service and ingress ..."
kubectl apply -f kubernetes/deployment.yaml || { echo "ERROR: deployment apply failed"; exit 1; }
kubectl apply -f kubernetes/service.yaml || { echo "ERROR: service apply failed"; exit 1; }
kubectl apply -f kubernetes/ingress.yaml || { echo "ERROR: ingress apply failed (is the AWS Load Balancer Controller installed?)"; exit 1; }

echo "Waiting for the rollout ..."
if ! kubectl rollout status deployment/"$APP_NAME" -n "$NAMESPACE" --timeout=300s; then
  echo "ERROR: the rollout did not complete."
  echo "Inspect:  kubectl describe pods -n $NAMESPACE   and   kubectl logs deployment/$APP_NAME -n $NAMESPACE"
  echo "Roll back: kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
  exit 1
fi

kubectl get pods,svc,ingress -n "$NAMESPACE"

INGRESS_HOST=$(kubectl get ingress "${APP_NAME}-ingress" -n "$NAMESPACE" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
if [ -n "$INGRESS_HOST" ]; then
  echo "Application URL: http://$INGRESS_HOST (health: http://$INGRESS_HOST/actuator/health)"
else
  echo "The load balancer address is not assigned yet. Check again with: kubectl get ingress -n $NAMESPACE"
fi

echo "To roll back this release: kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
