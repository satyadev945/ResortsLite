@echo off & setlocal enabledelayedexpansion
rem Builds the image of m-mono-jv-mqs and pushes it to AWS ECR or Docker Hub.
rem Run from the repository root with scripts\build-push.bat

set "PROJECT_NAME=M-mono-Jv-Mqs"
set "TMP_OUT=%TEMP%\mmjm_build_push_out.txt"
set "IMAGE_NAME="
powershell -NoProfile -Command "$n='!PROJECT_NAME!'.ToLower(); ($n -replace '[^a-z0-9]+','-').Trim('-')" > "!TMP_OUT!"
set /p IMAGE_NAME=<"!TMP_OUT!"
if not defined IMAGE_NAME (
    echo Could not compute the image name
    exit /b 1
)

echo === Build and push !IMAGE_NAME! ===
echo Select the registry
echo   1. AWS ECR (target platform)
echo   2. Docker Hub
set /p REGISTRY_CHOICE="Enter 1 or 2: "

if "!REGISTRY_CHOICE!"=="1" (
    set /p AWS_REGION="Enter the AWS region (for example us-east-1): "
    set /p AWS_ACCOUNT_ID="Enter the AWS account ID: "
    set /p ECR_REPO="Enter the ECR repository name, Enter for the default: "
    if not defined ECR_REPO set "ECR_REPO=!IMAGE_NAME!"
    if not defined AWS_REGION (
        echo The AWS region is required
        exit /b 1
    )
    if not defined AWS_ACCOUNT_ID (
        echo The AWS account ID is required
        exit /b 1
    )
    set "REGISTRY_URL=!AWS_ACCOUNT_ID!.dkr.ecr.!AWS_REGION!.amazonaws.com"
    set "REPO_PATH=!ECR_REPO!"
) else if "!REGISTRY_CHOICE!"=="2" (
    set /p DOCKER_USERNAME="Enter the Docker Hub username: "
    set /p DOCKER_PASSWORD="Enter the Docker Hub password or access token: "
    set /p DOCKER_REPO="Enter the repository name, Enter for the default: "
    if not defined DOCKER_REPO set "DOCKER_REPO=!IMAGE_NAME!"
    if not defined DOCKER_USERNAME (
        echo The Docker Hub username is required
        exit /b 1
    )
    set "REGISTRY_URL=docker.io"
    set "REPO_PATH=!DOCKER_USERNAME!/!DOCKER_REPO!"
) else (
    echo Invalid choice
    exit /b 1
)

set "IMAGE_TAG="
set /p IMAGE_TAG="Enter IMAGE_TAG, Enter for latest: "
if not defined IMAGE_TAG set "IMAGE_TAG=latest"

rem Sanitize the tag and build the full image name with PowerShell string manipulation
set "RAW_TAG=!IMAGE_TAG!"
set "RAW_REPO=!REPO_PATH!"
set "RAW_REGISTRY=!REGISTRY_URL!"
set "FULL_IMAGE_NAME="
powershell -NoProfile -Command "$t=($env:RAW_TAG.ToLower() -replace '[^a-z0-9._-]+','-').Trim('-'); if ($t -eq '') { $t='latest' }; $r=$env:RAW_REPO.ToLower(); $env:RAW_REGISTRY + '/' + $r + [char]58 + $t" > "!TMP_OUT!"
set /p FULL_IMAGE_NAME=<"!TMP_OUT!"
del "!TMP_OUT!" >nul 2>&1
if not defined FULL_IMAGE_NAME (
    echo Could not compute the full image name
    exit /b 1
)

echo Building image !FULL_IMAGE_NAME!
docker build -f Dockerfile -t !FULL_IMAGE_NAME! .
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
    if !ERRORLEVEL! neq 0 (echo Docker Hub login failed & exit /b 1)
)

echo Pushing !FULL_IMAGE_NAME!
docker push !FULL_IMAGE_NAME!
if !ERRORLEVEL! neq 0 (echo Docker push failed & exit /b 1)

echo Done. Image pushed to !FULL_IMAGE_NAME!
echo Use this image URI with scripts\deploy-image.bat
endlocal
