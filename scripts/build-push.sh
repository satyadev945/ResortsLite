#!/bin/bash
# Builds the application image and pushes it to Google Artifact Registry or Docker Hub.
# Run from the repository root: ./scripts/build-push.sh
set -e
set -o pipefail

PROJECT_NAME="Mono-Jav-Mqqsl-db-er3"
IMAGE_NAME=$(echo "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//;s/-*$//')

echo "=== Build and push: $IMAGE_NAME ==="

if [ ! -f "Dockerfile" ]; then
    echo "Dockerfile not found. Run this script from the repository root."
    exit 1
fi

echo "Select the registry:"
echo "  1. Google Artifact Registry (GCP GKE)"
echo "  2. Docker Hub"
read -r -p "Enter 1 or 2: " REGISTRY_CHOICE

if [ "$REGISTRY_CHOICE" = "1" ]; then
    command -v gcloud >/dev/null 2>&1 || { echo "gcloud is required but not installed."; exit 1; }
    read -r -p "Enter the GCP project ID: " GCP_PROJECT
    read -r -p "Enter the Artifact Registry region (for example us-central1): " GCP_REGION
    read -r -p "Enter the Artifact Registry repository name: " GCP_REPO
    if [ -z "$GCP_PROJECT" ] || [ -z "$GCP_REGION" ] || [ -z "$GCP_REPO" ]; then
        echo "The project ID, the region and the repository are required."
        exit 1
    fi
elif [ "$REGISTRY_CHOICE" = "2" ]; then
    read -r -p "Enter the Docker Hub username: " DOCKER_USERNAME
    read -r -s -p "Enter the Docker Hub password or access token: " DOCKER_PASSWORD
    echo ""
    if [ -z "$DOCKER_USERNAME" ] || [ -z "$DOCKER_PASSWORD" ]; then
        echo "The Docker Hub username and password are required."
        exit 1
    fi
else
    echo "Invalid choice: $REGISTRY_CHOICE"
    exit 1
fi

read -r -p "Enter IMAGE_TAG (press Enter for latest): " IMAGE_TAG
IMAGE_TAG=$(echo "$IMAGE_TAG" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9._-' '-' | sed 's/^-*//;s/-*$//')
if [ -z "$IMAGE_TAG" ]; then
    IMAGE_TAG="latest"
fi

if [ "$REGISTRY_CHOICE" = "1" ]; then
    GCP_REPO=$(echo "$GCP_REPO" | tr '[:upper:]' '[:lower:]')
    FULL_IMAGE_NAME="$GCP_REGION-docker.pkg.dev/$GCP_PROJECT/$GCP_REPO/$IMAGE_NAME:$IMAGE_TAG"
else
    DOCKER_USERNAME_LOWER=$(echo "$DOCKER_USERNAME" | tr '[:upper:]' '[:lower:]')
    FULL_IMAGE_NAME="$DOCKER_USERNAME_LOWER/$IMAGE_NAME:$IMAGE_TAG"
fi

echo "Image: $FULL_IMAGE_NAME"

echo "Step 1/3: building the image..."
docker build -f Dockerfile -t "$FULL_IMAGE_NAME" .
echo "Build finished."

echo "Step 2/3: logging in to the registry..."
if [ "$REGISTRY_CHOICE" = "1" ]; then
    ACTIVE_ACCOUNT=$(gcloud auth list --filter=status:ACTIVE --format="value(account)")
    if [ -z "$ACTIVE_ACCOUNT" ]; then
        echo "No active gcloud account, starting gcloud auth login..."
        gcloud auth login
    fi
    gcloud config set project "$GCP_PROJECT"
    gcloud auth configure-docker "$GCP_REGION-docker.pkg.dev" --quiet
else
    echo "$DOCKER_PASSWORD" | docker login --username "$DOCKER_USERNAME" --password-stdin
fi
echo "Login finished."

echo "Step 3/3: pushing the image..."
docker push "$FULL_IMAGE_NAME"

echo "Done. Image pushed: $FULL_IMAGE_NAME"
echo "Use this image URI when deploy-image.sh asks for it."
