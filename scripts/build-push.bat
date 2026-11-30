@echo off
setlocal enabledelayedexpansion
rem Builds the application image and pushes it to AWS ECR or Docker Hub.
rem Run from the repository root: scripts\build-push.bat

set PROJECT_NAME=Mono-Jav-Mqqsl-db-er2
set TMPFILE=%TEMP%\build-push-%RANDOM%.txt

powershell -NoProfile -Command "$n='!PROJECT_NAME!'.ToLower() -replace '[^a-z0-9]+','-'; Set-Content -Path '!TMPFILE!' -Value $n.Trim('-') -NoNewline"
if !ERRORLEVEL! neq 0 (echo Could not sanitize the image name & exit /b 1)
set /p IMAGE_NAME=<"!TMPFILE!"

echo === Build and push !IMAGE_NAME! ===

where docker >nul 2>&1
if !ERRORLEVEL! neq 0 (echo Docker is not installed or not in PATH & exit /b 1)

echo Select the registry
echo   1. AWS ECR
echo   2. Docker Hub
set /p REGISTRY_CHOICE="Enter 1 or 2: "

if "!REGISTRY_CHOICE!"=="1" (
    where aws >nul 2>&1
    if !ERRORLEVEL! neq 0 (echo The AWS CLI is not installed or not in PATH & exit /b 1)
    set /p AWS_REGION="Enter the AWS region (for example us-east-1): "
    set /p AWS_ACCOUNT_ID="Enter the AWS account ID: "
    if "!AWS_REGION!"=="" (echo The AWS region is required & exit /b 1)
    if "!AWS_ACCOUNT_ID!"=="" (echo The AWS account ID is required & exit /b 1)
    set REGISTRY_URL=!AWS_ACCOUNT_ID!.dkr.ecr.!AWS_REGION!.amazonaws.com
    set ECR_REPO=!IMAGE_NAME!
    set REPO_PATH=!REGISTRY_URL!/!ECR_REPO!
) else if "!REGISTRY_CHOICE!"=="2" (
    set /p DOCKER_USERNAME="Enter the Docker Hub username: "
    set /p DOCKER_PASSWORD="Enter the Docker Hub password or access token: "
    if "!DOCKER_USERNAME!"=="" (echo The Docker Hub username is required & exit /b 1)
    if "!DOCKER_PASSWORD!"=="" (echo The Docker Hub password is required & exit /b 1)
    set REPO_PATH=!DOCKER_USERNAME!/!IMAGE_NAME!
) else (
    echo Choose 1 or 2
    exit /b 1
)

set /p IMAGE_TAG="Enter IMAGE_TAG (press Enter for latest): "
if "!IMAGE_TAG!"=="" set IMAGE_TAG=latest

powershell -NoProfile -Command "$t='!IMAGE_TAG!'.ToLower() -replace '[^a-z0-9._-]+','-'; $t=$t.Trim('-'); if ($t -eq '') { $t='latest' }; Set-Content -Path '!TMPFILE!' -Value $t -NoNewline"
if !ERRORLEVEL! neq 0 (echo Could not sanitize the image tag & exit /b 1)
set /p IMAGE_TAG=<"!TMPFILE!"
del "!TMPFILE!" >nul 2>&1

echo Image to build !REPO_PATH! with tag !IMAGE_TAG!

echo Step 1 of 3 - Building the image...
docker build -f Dockerfile -t !REPO_PATH!:!IMAGE_TAG! .
if !ERRORLEVEL! neq 0 (echo Docker build failed & exit /b 1)

echo Step 2 of 3 - Logging in to the registry...
if "!REGISTRY_CHOICE!"=="1" (
    aws ecr get-login-password --region !AWS_REGION! | docker login --username AWS --password-stdin !REGISTRY_URL!
    if !ERRORLEVEL! neq 0 (echo ECR login failed & exit /b 1)
    aws ecr describe-repositories --repository-names !ECR_REPO! --region !AWS_REGION! >nul 2>&1
    if !ERRORLEVEL! neq 0 (echo Creating ECR repository... & aws ecr create-repository --repository-name !ECR_REPO! --region !AWS_REGION!)
) else (
    echo !DOCKER_PASSWORD! | docker login --username !DOCKER_USERNAME! --password-stdin
    if !ERRORLEVEL! neq 0 (echo Docker login failed & exit /b 1)
)

echo Step 3 of 3 - Pushing the image...
docker push !REPO_PATH!:!IMAGE_TAG!
if !ERRORLEVEL! neq 0 (echo Docker push failed & exit /b 1)

echo === Done. Image pushed to !REPO_PATH! with tag !IMAGE_TAG! ===
echo Use this image URI with scripts\deploy-image.bat
endlocal
