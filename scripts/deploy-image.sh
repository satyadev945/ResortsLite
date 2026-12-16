#!/bin/bash
# Despliega la imagen de mup-orce en AWS EKS con kubectl.
# Ejecutar desde la raiz del repositorio: ./scripts/deploy-image.sh
set -e
set -o pipefail

APP_NAME="mup-orce"
NAMESPACE="mup-orce"

command -v aws >/dev/null 2>&1 || { echo "Error: AWS CLI no esta instalado"; exit 1; }
command -v kubectl >/dev/null 2>&1 || { echo "Error: kubectl no esta instalado"; exit 1; }

read -r -p "Region de AWS (por ejemplo us-east-1): " AWS_REGION
read -r -p "Nombre del cluster EKS: " CLUSTER_NAME
read -r -p "URI completa de la imagen (registro/repositorio:tag): " IMAGE_URI
if [ -z "$AWS_REGION" ] || [ -z "$CLUSTER_NAME" ] || [ -z "$IMAGE_URI" ]; then
  echo "Error: region, cluster e imagen son obligatorios"
  exit 1
fi

read -r -p "Enter value for SPRING_PROFILES_ACTIVE (or press Enter to skip): " SPRING_PROFILES_ACTIVE
read -r -p "Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): " SPRING_DATASOURCE_URL
read -r -p "Enter value for SPRING_DATASOURCE_USERNAME (or press Enter to skip): " SPRING_DATASOURCE_USERNAME
read -r -p "Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): " APP_PAYMENT_ENDPOINT
read -r -p "Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): " APP_INVENTORY_ENDPOINT
read -r -p "Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): " APP_NOTIFICATION_ENDPOINT
read -r -s -p "Enter value for DB_PASSWORD (hidden): " DB_PASSWORD
echo

if [ -z "$DB_PASSWORD" ]; then
  echo "Error: DB_PASSWORD es obligatorio"
  exit 1
fi

# Valores por defecto para lo omitido (los de application.properties)
SPRING_PROFILES_ACTIVE=${SPRING_PROFILES_ACTIVE:-prod}
APP_PAYMENT_ENDPOINT=${APP_PAYMENT_ENDPOINT:-http://payment-svc.internal:9090/charge}
APP_INVENTORY_ENDPOINT=${APP_INVENTORY_ENDPOINT:-http://inventory-svc.internal:8081/rooms}
APP_NOTIFICATION_ENDPOINT=${APP_NOTIFICATION_ENDPOINT:-http://notify.internal:7070/send}
if [ -z "$SPRING_DATASOURCE_URL" ] || [ -z "$SPRING_DATASOURCE_USERNAME" ]; then
  echo "Error: SPRING_DATASOURCE_URL y SPRING_DATASOURCE_USERNAME son obligatorios (la base de datos es externa)"
  exit 1
fi

# El manifiesto original se restaura al terminar y se borran los .bak
ORIG_DEPLOYMENT=$(mktemp)
cp kubernetes/deployment.yaml "$ORIG_DEPLOYMENT"
cleanup() {
  cp "$ORIG_DEPLOYMENT" kubernetes/deployment.yaml
  rm -f "$ORIG_DEPLOYMENT" kubernetes/deployment.yaml.bak
}
trap cleanup EXIT

# Escapa los caracteres especiales de sed (delimitador |, & y \)
esc() { printf '%s' "$1" | sed -e 's/[\\|&]/\\&/g'; }

echo "Configurando kubectl para el cluster $CLUSTER_NAME ..."
aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME" || { echo "Error: no se pudo configurar kubectl"; exit 1; }
kubectl cluster-info || exit 1

echo "Aplicando el namespace ..."
kubectl apply -f kubernetes/namespace.yaml || { echo "Error al aplicar namespace.yaml"; exit 1; }

echo "Creando el Secret ${APP_NAME}-secrets ..."
kubectl create secret generic ${APP_NAME}-secrets -n ${NAMESPACE} --from-literal=DB_PASSWORD="$DB_PASSWORD" --dry-run=client -o yaml | kubectl apply -f - || { echo "Error al crear el Secret"; exit 1; }

echo "Sustituyendo los marcadores de deployment.yaml ..."
sed -i.bak "s|{{IMAGE_URI}}|$(esc "$IMAGE_URI")|g" kubernetes/deployment.yaml
sed -i.bak "s|{{NAMESPACE}}|$(esc "$NAMESPACE")|g" kubernetes/deployment.yaml
sed -i.bak "s|{{SPRING_PROFILES_ACTIVE}}|$(esc "$SPRING_PROFILES_ACTIVE")|g" kubernetes/deployment.yaml
sed -i.bak "s|{{SPRING_DATASOURCE_URL}}|$(esc "$SPRING_DATASOURCE_URL")|g" kubernetes/deployment.yaml
sed -i.bak "s|{{SPRING_DATASOURCE_USERNAME}}|$(esc "$SPRING_DATASOURCE_USERNAME")|g" kubernetes/deployment.yaml
sed -i.bak "s|{{APP_PAYMENT_ENDPOINT}}|$(esc "$APP_PAYMENT_ENDPOINT")|g" kubernetes/deployment.yaml
sed -i.bak "s|{{APP_INVENTORY_ENDPOINT}}|$(esc "$APP_INVENTORY_ENDPOINT")|g" kubernetes/deployment.yaml
sed -i.bak "s|{{APP_NOTIFICATION_ENDPOINT}}|$(esc "$APP_NOTIFICATION_ENDPOINT")|g" kubernetes/deployment.yaml
rm -f kubernetes/deployment.yaml.bak

echo "Aplicando deployment, service e ingress ..."
kubectl apply -f kubernetes/deployment.yaml || { echo "Error al aplicar deployment.yaml"; exit 1; }
kubectl apply -f kubernetes/service.yaml || { echo "Error al aplicar service.yaml"; exit 1; }
kubectl apply -f kubernetes/ingress.yaml || { echo "Error al aplicar ingress.yaml"; exit 1; }

echo "Esperando el despliegue ..."
if ! kubectl rollout status deployment/${APP_NAME} -n ${NAMESPACE} --timeout=300s; then
  echo "El despliegue ha fallado. Para volver a la version anterior:"
  echo "  kubectl rollout undo deployment/${APP_NAME} -n ${NAMESPACE}"
  echo "Para diagnosticar:"
  echo "  kubectl describe pods -n ${NAMESPACE}"
  echo "  kubectl logs deployment/${APP_NAME} -n ${NAMESPACE}"
  exit 1
fi

kubectl get pods,svc,ingress -n ${NAMESPACE}

INGRESS_HOST=$(kubectl get ingress ${APP_NAME}-ingress -n ${NAMESPACE} -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
if [ -n "$INGRESS_HOST" ]; then
  echo "URL de la aplicacion: http://${INGRESS_HOST}"
else
  echo "El ALB aun no tiene direccion. Consulte mas tarde con: kubectl get ingress -n ${NAMESPACE}"
fi
echo "Rollback si algo falla: kubectl rollout undo deployment/${APP_NAME} -n ${NAMESPACE}"
