#!/bin/bash
# Deploys the pushed image to AWS EKS. Run from the repository root: ./scripts/deploy-image.sh
set -e
set -o pipefail

NAME="mono-jav-mqqsl-db-er2"
NAMESPACE="$NAME"
DEPLOYMENT_FILE="kubernetes/deployment.yaml"

for tool in aws kubectl; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "ERROR: $tool is not installed or not in PATH" >&2
    exit 1
  fi
done

# The manifest keeps its {{placeholders}} in the repository: restore it when the script ends
ORIGINAL_DEPLOYMENT=$(mktemp)
cp "$DEPLOYMENT_FILE" "$ORIGINAL_DEPLOYMENT"
cleanup() {
  cp "$ORIGINAL_DEPLOYMENT" "$DEPLOYMENT_FILE"
  rm -f "$ORIGINAL_DEPLOYMENT" "${DEPLOYMENT_FILE}.bak"
}
trap cleanup EXIT

echo "=== Deploy ${NAME} to AWS EKS ==="
read -r -p "Enter the AWS region (for example us-east-1): " AWS_REGION
read -r -p "Enter the EKS cluster name: " CLUSTER_NAME
read -r -p "Enter the image URI (registry/repository:tag): " IMAGE_URI
if [ -z "$AWS_REGION" ] || [ -z "$CLUSTER_NAME" ] || [ -z "$IMAGE_URI" ]; then
  echo "ERROR: the region, the cluster name and the image URI are required" >&2
  exit 1
fi

ask() { # ask VAR default : prompts and falls back to the default when skipped
  local var="$1" default="$2" value
  read -r -p "Enter value for ${var} (or press Enter to skip)${default:+ [default ${default}]}: " value
  printf -v "$var" '%s' "${value:-$default}"
}

ask SPRING_DATASOURCE_URL "jdbc:sqlserver://db-prod.resorts-internal.com:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true"
ask REDIS_HOST "redis"
ask REDIS_PORT "6379"
ask REDIS_SSL "false"
ask PAYMENT_API_URL "http://payment-svc:9090/payments/charge"

echo "Credentials (typed values are not shown)"
read -r -s -p "Enter value for DB_USER: " DB_USER; echo
read -r -s -p "Enter value for DB_PASSWORD: " DB_PASSWORD; echo
read -r -s -p "Enter value for REDIS_PASSWORD (or press Enter to skip): " REDIS_PASSWORD; echo
if [ -z "$DB_USER" ] || [ -z "$DB_PASSWORD" ]; then
  echo "ERROR: DB_USER and DB_PASSWORD are required" >&2
  exit 1
fi

echo "Configuring kubectl for the cluster ${CLUSTER_NAME}..."
aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME" || { echo "ERROR: aws eks update-kubeconfig failed" >&2; exit 1; }
kubectl cluster-info || exit 1

echo "Creating the namespace..."
kubectl apply -f kubernetes/namespace.yaml || { echo "ERROR: namespace apply failed" >&2; exit 1; }

echo "Creating the Secret ${NAME}-secrets..."
kubectl create secret generic ${NAME}-secrets -n ${NAMESPACE} \
  --from-literal=DB_USER="$DB_USER" \
  --from-literal=DB_PASSWORD="$DB_PASSWORD" \
  --from-literal=REDIS_PASSWORD="$REDIS_PASSWORD" \
  --dry-run=client -o yaml | kubectl apply -f - || { echo "ERROR: secret creation failed" >&2; exit 1; }

# escape the characters that are special in a sed replacement
esc() { printf '%s' "$1" | sed -e 's/[&|\\]/\\&/g'; }

echo "Filling in the placeholders of ${DEPLOYMENT_FILE}..."
sed -i.bak 's|{{IMAGE_URI}}|'"$(esc "$IMAGE_URI")"'|g' "$DEPLOYMENT_FILE"
sed -i.bak 's|{{NAMESPACE}}|'"$NAMESPACE"'|g' "$DEPLOYMENT_FILE"
sed -i.bak 's|{{SPRING_DATASOURCE_URL}}|'"$(esc "$SPRING_DATASOURCE_URL")"'|g' "$DEPLOYMENT_FILE"
sed -i.bak 's|{{REDIS_HOST}}|'"$(esc "$REDIS_HOST")"'|g' "$DEPLOYMENT_FILE"
sed -i.bak 's|{{REDIS_PORT}}|'"$(esc "$REDIS_PORT")"'|g' "$DEPLOYMENT_FILE"
sed -i.bak 's|{{REDIS_SSL}}|'"$(esc "$REDIS_SSL")"'|g' "$DEPLOYMENT_FILE"
sed -i.bak 's|{{PAYMENT_API_URL}}|'"$(esc "$PAYMENT_API_URL")"'|g' "$DEPLOYMENT_FILE"
rm -f "${DEPLOYMENT_FILE}.bak"

echo "Applying the manifests..."
kubectl apply -f "$DEPLOYMENT_FILE" || { echo "ERROR: deployment apply failed" >&2; exit 1; }
kubectl apply -f kubernetes/service.yaml || { echo "ERROR: service apply failed" >&2; exit 1; }
kubectl apply -f kubernetes/ingress.yaml || { echo "ERROR: ingress apply failed" >&2; exit 1; }

echo "Waiting for the rollout..."
if ! kubectl rollout status deployment/${NAME} -n ${NAMESPACE} --timeout=300s; then
  echo "ERROR: the rollout did not finish." >&2
  echo "Rollback with: kubectl rollout undo deployment/${NAME} -n ${NAMESPACE}" >&2
  echo "Inspect with:  kubectl describe pods -n ${NAMESPACE} and kubectl logs deployment/${NAME} -n ${NAMESPACE}" >&2
  exit 1
fi

kubectl get pods,svc,ingress -n ${NAMESPACE}

INGRESS_HOST=$(kubectl get ingress ${NAME}-ingress -n ${NAMESPACE} -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
if [ -n "$INGRESS_HOST" ]; then
  echo "Application URL: http://${INGRESS_HOST}  (host rule ${NAME}.example.com: send the Host header or point your DNS name to this address)"
else
  echo "The load balancer address is not ready yet. Check again with: kubectl get ingress -n ${NAMESPACE}"
fi

echo "To roll back: kubectl rollout undo deployment/${NAME} -n ${NAMESPACE}"
echo "=== Deployment finished ==="
