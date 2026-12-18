#!/bin/bash
set -e
set -o pipefail

echo "=== Build and push ResortsLite ==="

read -p "Enter project name (default: resortsLite): " PROJECT_NAME
PROJECT_NAME="${PROJECT_NAME:-resortsLite}"
IMAGE_NAME=$(echo "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//;s/-*$//')
if [ -z "$IMAGE_NAME" ]; then
    echo "Error: project name did not sanitize to a usable image name"
    exit 1
fi
echo "Image name: $IMAGE_NAME"

echo ""
echo "Which registry should the image be pushed to?"
echo "  1) AWS ECR (target platform)"
echo "  2) Docker Hub"
read -p "Select [1/2] (default: 1): " REG_CHOICE
REG_CHOICE="${REG_CHOICE:-1}"

if [ "$REG_CHOICE" = "1" ]; then
    echo ""
    read -p "Enter AWS region (default: us-east-1): " AWS_REGION
    AWS_REGION="${AWS_REGION:-us-east-1}"
    read -p "Enter ECR repository name (default: $IMAGE_NAME): " ECR_REPO
    ECR_REPO="${ECR_REPO:-$IMAGE_NAME}"
    ECR_REPO=$(echo "$ECR_REPO" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9._-' '-' | sed 's/^-*//;s/-*$//')
    echo "Resolving AWS account id..."
    ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
    REGISTRY_URL="${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
    echo "Registry URL: $REGISTRY_URL"
elif [ "$REG_CHOICE" = "2" ]; then
    echo ""
    read -p "Enter Docker Hub username: " DOCKER_USERNAME
    if [ -z "$DOCKER_USERNAME" ]; then
        echo "Error: Docker Hub username is required"
        exit 1
    fi
    read -rsp "Enter Docker Hub password or access token: " DOCKER_PASSWORD
    echo
    if [ -z "$DOCKER_PASSWORD" ]; then
        echo "Error: Docker Hub password or access token is required"
        exit 1
    fi
    read -p "Enter Docker Hub repository name (default: $IMAGE_NAME): " DOCKER_REPO
    DOCKER_REPO="${DOCKER_REPO:-$IMAGE_NAME}"
    DOCKER_REPO=$(echo "$DOCKER_REPO" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9._-' '-' | sed 's/^-*//;s/-*$//')
else
    echo "Error: invalid registry selection: $REG_CHOICE"
    exit 1
fi

read -p "Enter image tag (default: latest): " IMAGE_TAG
IMAGE_TAG="${IMAGE_TAG:-latest}"
IMAGE_TAG=$(echo "$IMAGE_TAG" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9._-' '-' | sed 's/^-*//;s/-*$//')
if [ -z "$IMAGE_TAG" ]; then
    echo "Error: the image tag did not sanitize to a usable value"
    exit 1
fi

if [ "$REG_CHOICE" = "1" ]; then
    FULL_IMAGE_NAME="$REGISTRY_URL/$ECR_REPO:$IMAGE_TAG"
else
    FULL_IMAGE_NAME="$DOCKER_USERNAME/$DOCKER_REPO:$IMAGE_TAG"
fi

echo ""
echo "Building $FULL_IMAGE_NAME"
if [ "$REG_CHOICE" = "1" ]; then
    aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$REGISTRY_URL"
    echo "ECR login OK"
    if ! aws ecr describe-repositories --repository-names "$ECR_REPO" --region "$AWS_REGION" >/dev/null 2>&1; then
        echo "Repository $ECR_REPO does not exist - creating it"
        aws ecr create-repository --repository-name "$ECR_REPO" --region "$AWS_REGION"
    fi
else
    echo "$DOCKER_PASSWORD" | docker login --username "$DOCKER_USERNAME" --password-stdin
    echo "Docker Hub login OK"
fi

docker build -f Dockerfile -t "$FULL_IMAGE_NAME" .
echo "Build complete"

docker push "$FULL_IMAGE_NAME"
echo "Push complete: $FULL_IMAGE_NAME"
