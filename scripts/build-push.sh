#!/bin/bash
# Construye la imagen de Mono-orc2 y la sube a AWS ECR o a Docker Hub.
# Ejecutar desde la raiz del repositorio: ./scripts/build-push.sh
set -e
set -o pipefail

PROJECT_NAME="Mono-orc2"
IMAGE_NAME=$(echo "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//;s/-*$//')

echo "=== Build y push de la imagen $IMAGE_NAME ==="
command -v docker >/dev/null 2>&1 || { echo "ERROR: docker no esta instalado"; exit 1; }

echo "Seleccione el registro:"
echo "  1. AWS ECR"
echo "  2. Docker Hub"
read -r -p "Opcion (1 o 2): " REGISTRY_CHOICE

case "$REGISTRY_CHOICE" in
  1)
    command -v aws >/dev/null 2>&1 || { echo "ERROR: AWS CLI no esta instalado"; exit 1; }
    read -r -p "Region de AWS (ej. us-east-1): " AWS_REGION
    read -r -p "ID de la cuenta de AWS (12 digitos): " AWS_ACCOUNT_ID
    read -r -p "Nombre del repositorio ECR [$IMAGE_NAME]: " ECR_REPO
    ECR_REPO=${ECR_REPO:-$IMAGE_NAME}
    ;;
  2)
    read -r -p "Usuario de Docker Hub: " DOCKER_USERNAME
    read -r -s -p "Contrasena o token de Docker Hub: " DOCKER_PASSWORD
    echo ""
    read -r -p "Nombre del repositorio [$IMAGE_NAME]: " DOCKER_REPO
    DOCKER_REPO=${DOCKER_REPO:-$IMAGE_NAME}
    ;;
  *)
    echo "ERROR: opcion no valida"
    exit 1
    ;;
esac

read -r -p "IMAGE_TAG [latest]: " IMAGE_TAG
IMAGE_TAG=$(echo "$IMAGE_TAG" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9._-' '-' | sed 's/^-*//;s/-*$//')
IMAGE_TAG=${IMAGE_TAG:-latest}

if [ "$REGISTRY_CHOICE" = "1" ]; then
  REGISTRY_URL="$AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com"
  FULL_IMAGE_NAME="$REGISTRY_URL/$ECR_REPO:$IMAGE_TAG"
else
  FULL_IMAGE_NAME="$DOCKER_USERNAME/$DOCKER_REPO:$IMAGE_TAG"
fi

echo "Imagen: $FULL_IMAGE_NAME"

echo "[1/3] Construyendo la imagen..."
docker build -f Dockerfile -t "$FULL_IMAGE_NAME" .
echo "Build completado"

echo "[2/3] Iniciando sesion en el registro..."
if [ "$REGISTRY_CHOICE" = "1" ]; then
  aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $REGISTRY_URL
  echo "Verificando el repositorio ECR..."
  aws ecr describe-repositories --repository-names $ECR_REPO --region $AWS_REGION >/dev/null 2>&1 || aws ecr create-repository --repository-name $ECR_REPO --region $AWS_REGION
else
  echo "$DOCKER_PASSWORD" | docker login --username "$DOCKER_USERNAME" --password-stdin
fi

echo "[3/3] Subiendo la imagen..."
docker push "$FULL_IMAGE_NAME"

echo "Imagen subida: $FULL_IMAGE_NAME"
echo "Use este URI en scripts/deploy-image.sh"
