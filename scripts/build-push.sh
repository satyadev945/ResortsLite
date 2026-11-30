#!/bin/bash
# Builds the application image and pushes it to Google Artifact Registry or Docker Hub.
# Run from the repository root: ./scripts/build-push.sh
set -e
set -o pipefail

PROJECT_NAME="Mono-Jav-Mqqsl-db-e1"
IMAGE_NAME=$(echo "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//;s/-*$//')

echo "=== Build and push of $IMAGE_NAME ==="

if ! command -v docker >/dev/null 2>&1; then
  echo "ERROR: docker is not installed or not in the PATH"
  exit 1
fi

echo "Select the registry:"
echo "  1. Google Artifact Registry (GCP GKE)"
echo "  2. Docker Hub"
read -r -p "Enter 1 or 2: " REGISTRY_CHOICE

case "$REGISTRY_CHOICE" in
  1)
    if ! command -v gcloud >/dev/null 2>&1; then
      echo "ERROR: gcloud is not installed or not in the PATH"
      exit 1
    fi
    read -r -p "Enter the GCP project ID: " GCP_PROJECT
    read -r -p "Enter the Artifact Registry region (for example us-central1): " GCP_REGION
    read -r -p "Enter the Artifact Registry repository name: " AR_REPO
    if [ -z "$GCP_PROJECT" ] || [ -z "$GCP_REGION" ] || [ -z "$AR_REPO" ]; then
      echo "ERROR: project ID, region and repository are required"
      exit 1
    fi
    REGISTRY="$GCP_REGION-docker.pkg.dev/$GCP_PROJECT/$AR_REPO"
    ;;
  2)
    read -r -p "Enter your Docker Hub username: " DOCKER_USERNAME
    read -r -s -p "Enter your Docker Hub password or access token: " DOCKER_PASSWORD
    echo ""
    if [ -z "$DOCKER_USERNAME" ] || [ -z "$DOCKER_PASSWORD" ]; then
      echo "ERROR: Docker Hub username and password are required"
      exit 1
    fi
    REGISTRY=$(echo "$DOCKER_USERNAME" | tr '[:upper:]' '[:lower:]')
    ;;
  *)
    echo "ERROR: invalid choice, enter 1 or 2"
    exit 1
    ;;
esac

read -r -p "Enter the image tag (press Enter for latest): " IMAGE_TAG
IMAGE_TAG=$(echo "$IMAGE_TAG" | tr -cs 'A-Za-z0-9_.-' '-' | sed 's/^-*//;s/-*$//')
if [ -z "$IMAGE_TAG" ]; then
  IMAGE_TAG="latest"
fi

FULL_IMAGE_NAME="$REGISTRY/$IMAGE_NAME:$IMAGE_TAG"
echo "Image to build and push: $FULL_IMAGE_NAME"

if [ "$REGISTRY_CHOICE" = "1" ]; then
  echo "Step 1/3 - Authenticating with Google Cloud"
  if [ -z "$(gcloud auth list --filter=status:ACTIVE --format='value(account)')" ]; then
    gcloud auth login
  fi
  gcloud config set project "$GCP_PROJECT"
  echo "Configuring Docker for Artifact Registry"
  gcloud auth configure-docker "$GCP_REGION-docker.pkg.dev" --quiet
else
  echo "Step 1/3 - Logging in to Docker Hub"
  echo "$DOCKER_PASSWORD" | docker login --username "$DOCKER_USERNAME" --password-stdin
fi

echo "Step 2/3 - Building the image"
docker build -f Dockerfile -t "$FULL_IMAGE_NAME" .

echo "Step 3/3 - Pushing the image"
docker push "$FULL_IMAGE_NAME"

echo "Done. Pushed $FULL_IMAGE_NAME"
echo "Use this image URI when deploy-image.sh asks for it."
