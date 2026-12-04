#!/bin/bash
set -e

# build-push.sh — Build and push the ResortsLite container image to AWS ECR
# Usage: ./scripts/build-push.sh

echo "=== ResortsLite Build & Push to AWS ECR ==="

# --- Ask for AWS region ---
read -p "Enter AWS region (e.g. us-east-1): " AWS_REGION

# --- Ask for AWS account ID ---
read -p "Enter AWS account ID: " AWS_ACCOUNT_ID

# --- Ask for ECR repository name ---
read -p "Enter ECR repository name (default: resortslite): " ECR_REPO
ECR_REPO="${ECR_REPO:-resortslite}"

# --- Ask for image tag ---
read -p "Enter image tag (default: latest): " IMAGE_TAG
IMAGE_TAG="${IMAGE_TAG:-latest}"

# --- Derive project name and sanitize ---
PROJECT_NAME="ResortsLite"
IMAGE_NAME=$(echo "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//;s/-*$//')

# --- Build the full image name ---
REGISTRY_URL="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
FULL_IMAGE_NAME="${REGISTRY_URL}/${ECR_REPO}:${IMAGE_TAG}"

echo "Project name: $PROJECT_NAME"
echo "Image name:   $IMAGE_NAME"
echo "ECR repo:     $ECR_REPO"
echo "Image tag:    $IMAGE_TAG"
echo "Full image:   $FULL_IMAGE_NAME"

# --- AWS ECR login ---
echo "Logging in to AWS ECR..."
aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$REGISTRY_URL"

# --- Create ECR repository if it does not exist ---
echo "Checking if ECR repository exists..."
aws ecr describe-repositories --repository-names "$ECR_REPO" --region "$AWS_REGION" >/dev/null 2>&1 || \
  aws ecr create-repository --repository-name "$ECR_REPO" --region "$AWS_REGION"

# --- Build the Docker image ---
echo "Building Docker image..."
docker build -f Dockerfile -t "$FULL_IMAGE_NAME" .

# --- Push the Docker image ---
echo "Pushing Docker image to ECR..."
docker push "$FULL_IMAGE_NAME"

echo "=== Build and push complete ==="
echo "Image: $FULL_IMAGE_NAME"
