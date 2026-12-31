#!/bin/bash
# Builds the resortslite image and pushes it to Azure ACR or Docker Hub.
# Run from the repository root: ./scripts/build-push.sh
set -e
set -o pipefail

PROJECT_NAME="resortslite"
IMAGE_NAME=$(echo "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//;s/-*$//')

echo "=== Build and push $IMAGE_NAME ==="

if ! command -v docker >/dev/null 2>&1; then
    echo "ERROR: docker is not installed or not in PATH"
    exit 1
fi

echo "Select the registry:"
echo "  1. Azure Container Registry (ACR)"
echo "  2. Docker Hub"
read -r -p "Enter 1 or 2: " REGISTRY_CHOICE

if [ "$REGISTRY_CHOICE" = "1" ]; then
    if ! command -v az >/dev/null 2>&1; then
        echo "ERROR: the Azure CLI (az) is not installed or not in PATH"
        exit 1
    fi
    read -r -p "Enter the ACR name (without .azurecr.io): " ACR_NAME
    if [ -z "$ACR_NAME" ]; then
        echo "ERROR: the ACR name is required"
        exit 1
    fi
    REGISTRY="${ACR_NAME}.azurecr.io"
elif [ "$REGISTRY_CHOICE" = "2" ]; then
    read -r -p "Enter your Docker Hub username: " DOCKER_USERNAME
    read -r -s -p "Enter your Docker Hub password or access token: " DOCKER_PASSWORD
    echo ""
    if [ -z "$DOCKER_USERNAME" ] || [ -z "$DOCKER_PASSWORD" ]; then
        echo "ERROR: the Docker Hub username and password are required"
        exit 1
    fi
    REGISTRY=$(echo "$DOCKER_USERNAME" | tr '[:upper:]' '[:lower:]')
else
    echo "ERROR: choose 1 or 2"
    exit 1
fi

read -r -p "Enter IMAGE_TAG (press Enter for latest): " IMAGE_TAG
IMAGE_TAG=$(echo "$IMAGE_TAG" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9._-' '-' | sed 's/^-*//;s/-*$//')
if [ -z "$IMAGE_TAG" ]; then
    IMAGE_TAG="latest"
fi

FULL_IMAGE_NAME="${REGISTRY}/${IMAGE_NAME}:${IMAGE_TAG}"
echo "Image to build and push: $FULL_IMAGE_NAME"

echo "Logging in to the registry..."
if [ "$REGISTRY_CHOICE" = "1" ]; then
    az acr login --name $ACR_NAME
else
    echo "$DOCKER_PASSWORD" | docker login --username "$DOCKER_USERNAME" --password-stdin
fi
echo "Login succeeded"

echo "Building the image..."
docker build -f Dockerfile -t "$FULL_IMAGE_NAME" .
echo "Build succeeded"

echo "Pushing the image..."
docker push "$FULL_IMAGE_NAME"
echo "Push succeeded"

echo "Done. Use this image URI for scripts/deploy-image.sh: $FULL_IMAGE_NAME"
