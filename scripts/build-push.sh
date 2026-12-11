#!/bin/bash
# Builds the resortslite image and pushes it to Azure ACR or Docker Hub.
# Run from the repository root: ./scripts/build-push.sh
set -e
set -o pipefail

PROJECT_NAME="resortslite"
IMAGE_NAME=$(echo "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//;s/-*$//')

echo "=== Build and push ${IMAGE_NAME} ==="
echo "Select the registry:"
echo "  1. Azure Container Registry (ACR)"
echo "  2. Docker Hub"
read -r -p "Enter 1 or 2: " REGISTRY_CHOICE

if [ "$REGISTRY_CHOICE" = "1" ]; then
    read -r -p "Enter the ACR name (without .azurecr.io): " ACR_NAME
    if [ -z "$ACR_NAME" ]; then
        echo "ACR name is required"
        exit 1
    fi
    REGISTRY="${ACR_NAME}.azurecr.io"
elif [ "$REGISTRY_CHOICE" = "2" ]; then
    read -r -p "Enter your Docker Hub username: " DOCKER_USERNAME
    read -r -s -p "Enter your Docker Hub password or access token: " DOCKER_PASSWORD
    echo
    if [ -z "$DOCKER_USERNAME" ] || [ -z "$DOCKER_PASSWORD" ]; then
        echo "Docker Hub username and password are required"
        exit 1
    fi
    REGISTRY="$DOCKER_USERNAME"
else
    echo "Invalid choice: $REGISTRY_CHOICE"
    exit 1
fi

read -r -p "Enter IMAGE_TAG (press Enter for latest): " IMAGE_TAG
IMAGE_TAG=$(echo "$IMAGE_TAG" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9._-' '-' | sed 's/^[-.]*//;s/[-.]*$//')
if [ -z "$IMAGE_TAG" ]; then
    IMAGE_TAG="latest"
fi

FULL_IMAGE_NAME="${REGISTRY}/${IMAGE_NAME}:${IMAGE_TAG}"
echo "Image: ${FULL_IMAGE_NAME}"

echo "Building the Docker image..."
docker build -f Dockerfile -t "$FULL_IMAGE_NAME" .
echo "Build finished."

if [ "$REGISTRY_CHOICE" = "1" ]; then
    echo "Logging in to Azure ACR ${ACR_NAME}..."
    az acr login --name $ACR_NAME
else
    echo "Logging in to Docker Hub..."
    echo "$DOCKER_PASSWORD" | docker login --username "$DOCKER_USERNAME" --password-stdin
fi

echo "Pushing ${FULL_IMAGE_NAME}..."
docker push "$FULL_IMAGE_NAME"
echo "Push finished: ${FULL_IMAGE_NAME}"
echo "Use this image URI with scripts/deploy-image.sh"
