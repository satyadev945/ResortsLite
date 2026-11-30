#!/bin/bash
set -e

# Build and push script for ResortsLite to AWS ECR

# Ask for registry details
read -p "Enter AWS region (e.g., us-east-1): " AWS_REGION
read -p "Enter ECR registry URL (e.g., 123456789012.dkr.ecr.us-east-1.amazonaws.com): " REGISTRY_URL
read -p "Enter ECR repository name: " ECR_REPO
read -p "Enter image tag (or press Enter for 'latest'): " IMAGE_TAG

# Sanitize image name
PROJECT_NAME="ResortsLite"
IMAGE_NAME=$(echo "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//;s/-*$//')

# Set tag (default to latest)
if [ -z "$IMAGE_TAG" ]; then
    IMAGE_TAG="latest"
fi

# Sanitize tag
IMAGE_TAG=$(echo "$IMAGE_TAG" | tr -cs 'a-z0-9._-' '-' | sed 's/^-*//;s/-*$//')

# Build full image name
FULL_IMAGE_NAME="${REGISTRY_URL}/${ECR_REPO}:${IMAGE_TAG}"

echo "=== Building and Pushing Docker Image ==="
echo "Image: ${FULL_IMAGE_NAME}"
echo "Region: ${AWS_REGION}"
echo ""

# Authenticate with ECR
echo "Authenticating with AWS ECR..."
aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$REGISTRY_URL"

# Create repository if it doesn't exist
echo "Checking if ECR repository exists..."
aws ecr describe-repositories --repository-names "$ECR_REPO" --region "$AWS_REGION" >/dev/null 2>&1 || aws ecr create-repository --repository-name "$ECR_REPO" --region "$AWS_REGION"

# Build the Docker image
echo "Building Docker image..."
docker build -f Dockerfile -t "$FULL_IMAGE_NAME" .

# Push the image
echo "Pushing Docker image to ECR..."
docker push "$FULL_IMAGE_NAME"

echo ""
echo "=== Build and Push Complete ==="
echo "Image pushed: ${FULL_IMAGE_NAME}"
