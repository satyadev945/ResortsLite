#!/bin/bash
# Despliega la imagen de Mono-orc2 en AWS EKS con kubectl.
# Ejecutar desde la raiz del repositorio: ./scripts/deploy-image.sh
set -e
set -o pipefail

APP_NAME="mono-orc2"
NAMESPACE="mono-orc2"

echo "=== Despliegue de $APP_NAME en AWS EKS ==="

command -v aws >/dev/null 2>&1 || { echo "ERROR: AWS CLI no esta instalado"; exit 1; }
command -v kubectl >/dev/null 2>&1 || { echo "ERROR: kubectl no esta instalado"; exit 1; }

read -r -p "Region de AWS (ej. us-east-1): " AWS_REGION
read -r -p "Nombre del cluster EKS: " CLUSTER_NAME
read -r -p "URI completo de la imagen (registro/repositorio:tag): " IMAGE_URI

if [ -z "$AWS_REGION" ] || [ -z "$CLUSTER_NAME" ] || [ -z "$IMAGE_URI" ]; then
  echo "ERROR: region, cluster e imagen son obligatorios"
  exit 1
fi

# Variables de entorno de la aplicacion (Enter usa el valor por defecto de la configuracion)
read -r -p "Enter value for SPRING_PROFILES_ACTIVE (or press Enter to skip) [prod]: " SPRING_PROFILES_ACTIVE
SPRING_PROFILES_ACTIVE=${SPRING_PROFILES_ACTIVE:-prod}
read -r -p "Enter value for SPRING_DATASOURCE_URL (or press Enter to skip) [jdbc:oracle:thin:@db-prod.resorts-internal.com:1521:ORCL]: " SPRING_DATASOURCE_URL
SPRING_DATASOURCE_URL=${SPRING_DATASOURCE_URL:-jdbc:oracle:thin:@db-prod.resorts-internal.com:1521:ORCL}
read -r -p "Enter value for SPRING_DATASOURCE_USERNAME (or press Enter to skip) [admin]: " SPRING_DATASOURCE_USERNAME
SPRING_DATASOURCE_USERNAME=${SPRING_DATASOURCE_USERNAME:-admin}
read -r -p "Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip) [http://payment-svc.internal:9090/charge]: " APP_PAYMENT_ENDPOINT
APP_PAYMENT_ENDPOINT=${APP_PAYMENT_ENDPOINT:-http://payment-svc.internal:9090/charge}
read -r -p "Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip) [http://inventory-svc.internal:8081/rooms]: " APP_INVENTORY_ENDPOINT
APP_INVENTORY_ENDPOINT=${APP_INVENTORY_ENDPOINT:-http://inventory-svc.internal:8081/rooms}
read -r -p "Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip) [http://notify.internal:7070/send]: " APP_NOTIFICATION_ENDPOINT
APP_NOTIFICATION_ENDPOINT=${APP_NOTIFICATION_ENDPOINT:-http://notify.internal:7070/send}

# Credencial: sin eco en la terminal
read -r -s -p "Enter value for DB_PASSWORD (input hidden): " DB_PASSWORD
echo ""
if [ -z "$DB_PASSWORD" ]; then
  echo "ERROR: DB_PASSWORD es obligatorio"
  exit 1
fi

echo "[1/6] Configurando kubectl para el cluster $CLUSTER_NAME..."
aws eks update-kubeconfig --region $AWS_REGION --name $CLUSTER_NAME || { echo "ERROR: no se pudo configurar kubectl"; exit 1; }
kubectl cluster-info || exit 1

echo "[2/6] Aplicando namespace.yaml..."
kubectl apply -f kubernetes/namespace.yaml || { echo "ERROR: fallo al crear el namespace"; exit 1; }

echo "[3/6] Creando el Secret $APP_NAME-secrets..."
kubectl create secret generic $APP_NAME-secrets -n $NAMESPACE --from-literal=DB_PASSWORD="$DB_PASSWORD" --dry-run=client -o yaml | kubectl apply -f - || { echo "ERROR: fallo al crear el Secret"; exit 1; }

echo "[4/6] Preparando deployment.yaml..."
cp kubernetes/deployment.yaml "${TMPDIR:-/tmp}/$APP_NAME-deployment.yaml.orig"
restore_manifest() {
  cp "${TMPDIR:-/tmp}/$APP_NAME-deployment.yaml.orig" kubernetes/deployment.yaml
  rm -f "${TMPDIR:-/tmp}/$APP_NAME-deployment.yaml.orig" kubernetes/deployment.yaml.bak
}
trap restore_manifest EXIT

# Escapa los caracteres especiales de sed (& y |) en los valores
esc() { printf '%s' "$1" | sed -e 's/[&|\\]/\\&/g'; }

IMAGE_URI_ESC=$(esc "$IMAGE_URI")
sed -i.bak 's|{{IMAGE_URI}}|'"$IMAGE_URI_ESC"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{NAMESPACE}}|'"$NAMESPACE"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{SPRING_PROFILES_ACTIVE}}|'"$(esc "$SPRING_PROFILES_ACTIVE")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{SPRING_DATASOURCE_URL}}|'"$(esc "$SPRING_DATASOURCE_URL")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{SPRING_DATASOURCE_USERNAME}}|'"$(esc "$SPRING_DATASOURCE_USERNAME")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_PAYMENT_ENDPOINT}}|'"$(esc "$APP_PAYMENT_ENDPOINT")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_INVENTORY_ENDPOINT}}|'"$(esc "$APP_INVENTORY_ENDPOINT")"'|g' kubernetes/deployment.yaml
sed -i.bak 's|{{APP_NOTIFICATION_ENDPOINT}}|'"$(esc "$APP_NOTIFICATION_ENDPOINT")"'|g' kubernetes/deployment.yaml
rm -f kubernetes/deployment.yaml.bak

echo "[5/6] Aplicando deployment, service e ingress..."
kubectl apply -f kubernetes/deployment.yaml || { echo "ERROR: fallo al aplicar deployment.yaml"; exit 1; }
kubectl apply -f kubernetes/service.yaml || { echo "ERROR: fallo al aplicar service.yaml"; exit 1; }
kubectl apply -f kubernetes/ingress.yaml || { echo "ERROR: fallo al aplicar ingress.yaml"; exit 1; }

echo "[6/6] Esperando el rollout..."
if ! kubectl rollout status deployment/$APP_NAME -n $NAMESPACE --timeout=300s; then
  echo "ERROR: el rollout fallo."
  echo "Rollback:  kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
  echo "Diagnostico:  kubectl describe pods -n $NAMESPACE  y  kubectl logs deployment/$APP_NAME -n $NAMESPACE"
  exit 1
fi

kubectl get pods,svc,ingress -n $NAMESPACE

INGRESS_HOST=$(kubectl get ingress $APP_NAME-ingress -n $NAMESPACE -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
if [ -n "$INGRESS_HOST" ]; then
  echo "URL de la aplicacion: http://$INGRESS_HOST"
else
  echo "El ALB aun no tiene direccion. Consulte luego: kubectl get ingress -n $NAMESPACE"
fi

echo "Despliegue completado."
echo "Para volver a la version anterior: kubectl rollout undo deployment/$APP_NAME -n $NAMESPACE"
