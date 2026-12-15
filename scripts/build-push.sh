#!/bin/bash
set -e

# ResdpMono — build and push image to AWS ECR (AWS EKS) or Docker Hub

PROJECT_NAME="ResdpMono"
IMAGE_NAME=$(echo "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//;s/-*$//')

echo "ResdpMono image build and push"
echo ""
echo "Select a registry:"
echo "  1. AWS ECR (AWS EKS)"
echo "  2. Docker Hub"
read -rp "Enter choice (1 or 2): " REGISTRY_CHOICE

AWS_REGION=""
REGISTRY_URL=""
ECR_REPO=""
DOCKER_USERNAME=""
DOCKER_PASSWORD=""
DOCKER_REPO=""

if [ "$REGISTRY_CHOICE" = "1" ]; then
  read -rp "Enter AWS region: " AWS_REGION
  read -rp "Enter ECR registry URL (e.g. 123456789012.dkr.ecr.us-east-1.amazonaws.com): " REGISTRY_URL
  read -rp "Enter ECR repository name (press Enter to use '$IMAGE_NAME'): " ECR_REPO
  ECR_REPO="${ECR_REPO:-$IMAGE_NAME}"
elif [ "$REGISTRY_CHOICE" = "2" ]; then
  read -rp "Enter Docker Hub username: " DOCKER_USERNAME
  read -rsp "Enter Docker Hub password or access token: " DOCKER_PASSWORD
  echo ""
  read -rp "Enter Docker Hub repository path (e.g. myuser/$IMAGE_NAME; press Enter to use '<username>/$IMAGE_NAME'): " DOCKER_REPO
  DOCKER_REPO="${DOCKER_REPO:-$DOCKER_USERNAME/$IMAGE_NAME}"
else
  echo "Invalid choice: $REGISTRY_CHOICE"
  exit 1
fi

read -rp "Enter image tag (press Enter for 'latest'): " IMAGE_TAG
IMAGE_TAG=$(echo "$IMAGE_TAG" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//;s/-*$//')
IMAGE_TAG="${IMAGE_TAG:-latest}"

if [ "$REGISTRY_CHOICE" = "1" ]; then
  FULL_IMAGE_NAME="$REGISTRY_URL/$ECR_REPO:$IMAGE_TAG"
else
  FULL_IMAGE_NAME="$DOCKER_REPO:$IMAGE_TAG"
fi

echo ""
echo "Building image: $FULL_IMAGE_NAME"
docker build -f Dockerfile -t "$FULL_IMAGE_NAME" .

if [ "$REGISTRY_CHOICE" = "1" ]; then
  echo "Logging in to AWS ECR..."
  aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$REGISTRY_URL"

  echo "Checking whether repository $ECR_REPO exists..."
  if ! aws ecr describe-repositories --repository-names "$ECR_REPO" --region "$AWS_REGION" >/dev/null 2>&1; then
    echo "Creating repository $ECR_REPO..."
    aws ecr create-repository --repository-name "$ECR_REPO" --region "$AWS_REGION"
  fi
else
  echo "Logging in to Docker Hub..."
  echo "$DOCKER_PASSWORD" | docker login --username "$DOCKER_USERNAME" --password-stdin
fi

echo "Pushing image: $FULL_IMAGE_NAME"
docker push "$FULL_IMAGE_NAME"

echo ""
echo "Done. Image: $FULL_IMAGE_NAME"
