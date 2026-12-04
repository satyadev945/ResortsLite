@echo off
setlocal enabledelayedexpansion

REM build-push.bat - Build and push the ResortsLite container image to AWS ECR
REM Usage: scripts\build-push.bat

echo === ResortsLite Build ^& Push to AWS ECR ===

REM --- Ask for AWS region ---
set /p AWS_REGION="Enter AWS region (e.g. us-east-1): "

REM --- Ask for AWS account ID ---
set /p AWS_ACCOUNT_ID="Enter AWS account ID: "

REM --- Ask for ECR repository name ---
set /p ECR_REPO="Enter ECR repository name (default: resortslite): "
if "!ECR_REPO!"=="" set ECR_REPO=resortslite

REM --- Ask for image tag ---
set /p IMAGE_TAG="Enter image tag (default: latest): "
if "!IMAGE_TAG!"=="" set IMAGE_TAG=latest

REM --- Derive project name and sanitize via PowerShell ---
set PROJECT_NAME=ResortsLite
for /f "delims=" %%i in ('powershell -command "($PROJECT_NAME.ToLower() -creplace '[^a-z0-9]', '-') -creplace '^-+|-+$','''") do set IMAGE_NAME=%%i

REM --- Build the full image name ---
set REGISTRY_URL=!AWS_ACCOUNT_ID!.dkr.ecr.!AWS_REGION!.amazonaws.com
set FULL_IMAGE_NAME=!REGISTRY_URL!/!ECR_REPO!:!IMAGE_TAG!

echo Project name: %PROJECT_NAME%
echo Image name:   !IMAGE_NAME!
echo ECR repo:     !ECR_REPO!
echo Image tag:    !IMAGE_TAG!
echo Full image:   !FULL_IMAGE_NAME!

REM --- AWS ECR login ---
echo Logging in to AWS ECR...
aws ecr get-login-password --region !AWS_REGION! | docker login --username AWS --password-stdin !REGISTRY_URL!
if !ERRORLEVEL! neq 0 (
    echo ECR login failed
    exit /b 1
)

REM --- Create ECR repository if it does not exist ---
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

REM --- Build the Docker image ---
echo Building Docker image...
docker build -f Dockerfile -t !FULL_IMAGE_NAME! .
if !ERRORLEVEL! neq 0 (
    echo Docker build failed
    exit /b 1
)

REM --- Push the Docker image ---
echo Pushing Docker image to ECR...
docker push !FULL_IMAGE_NAME!
if !ERRORLEVEL! neq 0 (
    echo Docker push failed
    exit /b 1
)

echo === Build and push complete ===
echo Image: !FULL_IMAGE_NAME!
