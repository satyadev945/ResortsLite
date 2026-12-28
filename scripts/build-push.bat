@echo off & setlocal enabledelayedexpansion
rem Build the application image and push it to AWS ECR or Docker Hub.
rem Run from the repository root with scripts\build-push.bat

set "PROJECT_NAME=M-mono-Jv-Mqs-2"
set "IMAGE_NAME=m-mono-jv-mqs-2"

where docker >nul 2>&1
if !ERRORLEVEL! neq 0 (echo docker is not installed or not in PATH & exit /b 1)

echo Select the container registry
echo   1. AWS ECR - the target platform registry
echo   2. Docker Hub
set /p REGISTRY_CHOICE="Enter choice 1 or 2: "

if "!REGISTRY_CHOICE!"=="1" (
    where aws >nul 2>&1
    if !ERRORLEVEL! neq 0 (echo The AWS CLI is not installed or not in PATH & exit /b 1)
    set /p AWS_REGION="Enter AWS region, for example us-east-1: "
    set /p AWS_ACCOUNT_ID="Enter AWS account ID: "
    set /p ECR_REPO="Enter ECR repository name, press Enter for the default: "
    if "!ECR_REPO!"=="" set "ECR_REPO=!IMAGE_NAME!"
    set "REGISTRY_URL=!AWS_ACCOUNT_ID!.dkr.ecr.!AWS_REGION!.amazonaws.com"
    set "REPO_PATH=!ECR_REPO!"
) else if "!REGISTRY_CHOICE!"=="2" (
    set /p DOCKER_USERNAME="Enter Docker Hub username: "
    set /p DOCKER_PASSWORD="Enter Docker Hub password or access token: "
    set "REGISTRY_URL=docker.io"
    set "REPO_PATH=!DOCKER_USERNAME!/!IMAGE_NAME!"
) else (
    echo Invalid choice
    exit /b 1
)

set /p IMAGE_TAG="Enter IMAGE_TAG, press Enter for latest: "
if not "!IMAGE_TAG!"=="" (
    powershell -NoProfile -Command "($env:IMAGE_TAG).ToLower() -replace '[^a-z0-9._-]+','-' -replace '^-+','' -replace '-+$','' | Set-Content -NoNewline -Path ($env:TEMP + '\image-tag.txt')"
    set "IMAGE_TAG="
    set /p IMAGE_TAG=<"%TEMP%\image-tag.txt"
    del "%TEMP%\image-tag.txt" >nul 2>&1
)
if "!IMAGE_TAG!"=="" set "IMAGE_TAG=latest"

set "IMAGE_REPO=!REGISTRY_URL!/!REPO_PATH!"

echo Building image !IMAGE_REPO! with tag !IMAGE_TAG!
docker build -f Dockerfile -t "!IMAGE_REPO!:!IMAGE_TAG!" .
if !ERRORLEVEL! neq 0 (echo Docker build failed & exit /b 1)

if "!REGISTRY_CHOICE!"=="1" (
    echo Logging in to AWS ECR
    aws ecr get-login-password --region !AWS_REGION! | docker login --username AWS --password-stdin !REGISTRY_URL!
    if !ERRORLEVEL! neq 0 (echo ECR login failed & exit /b 1)
    aws ecr describe-repositories --repository-names !ECR_REPO! --region !AWS_REGION! >nul 2>&1
    if !ERRORLEVEL! neq 0 (echo Creating ECR repository... & aws ecr create-repository --repository-name !ECR_REPO! --region !AWS_REGION!)
) else (
    echo Logging in to Docker Hub
    echo !DOCKER_PASSWORD! | docker login --username !DOCKER_USERNAME! --password-stdin
    if !ERRORLEVEL! neq 0 (echo Docker login failed & exit /b 1)
)

echo Pushing !IMAGE_REPO! with tag !IMAGE_TAG!
docker push "!IMAGE_REPO!:!IMAGE_TAG!"
if !ERRORLEVEL! neq 0 (echo Docker push failed & exit /b 1)

echo Done. Image pushed to !IMAGE_REPO! with tag !IMAGE_TAG!
echo Use the full image URI as repository plus colon plus tag with scripts\deploy-image.bat
endlocal
