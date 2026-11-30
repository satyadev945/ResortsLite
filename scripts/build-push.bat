@echo off
setlocal enabledelayedexpansion

REM Build and push script for ResortsLite to AWS ECR

REM Ask for registry details
set /p AWS_REGION="Enter AWS region (e.g., us-east-1): "
set /p REGISTRY_URL="Enter ECR registry URL (e.g., 123456789012.dkr.ecr.us-east-1.amazonaws.com): "
set /p ECR_REPO="Enter ECR repository name: "
set /p IMAGE_TAG="Enter image tag (or press Enter for 'latest'): "

REM Sanitize image name
set PROJECT_NAME=ResortsLite
set IMAGE_NAME=resorts-lite

REM Set tag (default to latest)
if "!IMAGE_TAG!"=="" (
    set IMAGE_TAG=latest
)

REM Build full image name
set FULL_IMAGE_NAME=!REGISTRY_URL!/!ECR_REPO!:!IMAGE_TAG!

echo === Building and Pushing Docker Image ===
echo Image: !FULL_IMAGE_NAME!
echo Region: !AWS_REGION!
echo.

REM Authenticate with ECR
echo Authenticating with AWS ECR...
aws ecr get-login-password --region !AWS_REGION! | docker login --username AWS --password-stdin !REGISTRY_URL!
if !ERRORLEVEL! neq 0 (
    echo ECR login failed
    exit /b 1
)

REM Create repository if it doesn't exist
echo Checking if ECR repository exists...
aws ecr describe-repositories --repository-names !ECR_REPO! --region !AWS_REGION! >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo Creating ECR repository...
    aws ecr create-repository --repository-name !ECR_REPO! --region !AWS_REGION!
    if !ERRORLEVEL! neq 0 (
        echo Failed to create ECR repository
        exit /b 1
    )
)

REM Build the Docker image
echo Building Docker image...
docker build -f Dockerfile -t !FULL_IMAGE_NAME! .
if !ERRORLEVEL! neq 0 (
    echo Docker build failed
    exit /b 1
)

REM Push the image
echo Pushing Docker image to ECR...
docker push !FULL_IMAGE_NAME!
if !ERRORLEVEL! neq 0 (
    echo Docker push failed
    exit /b 1
)

echo.
echo === Build and Push Complete ===
echo Image pushed: !FULL_IMAGE_NAME!

endlocal
