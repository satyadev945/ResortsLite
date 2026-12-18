@echo off
setlocal enabledelayedexpansion

echo Build and push ResortsLite

set /p PROJECT_NAME="Enter project name (default resortsLite): "
if "!PROJECT_NAME!"=="" set "PROJECT_NAME=resortsLite"

powershell -NoProfile -Command "Write-Output (('%PROJECT_NAME%'.ToLower()) -replace '[^a-z0-9]','-' -replace '-+','-' -replace '^-+','' -replace '-+$','')" > "%TEMP%\sanitize_name.tmp"
set /p IMAGE_NAME=< "%TEMP%\sanitize_name.tmp"
del /q "%TEMP%\sanitize_name.tmp"

if "!IMAGE_NAME!"=="" (
    echo Project name did not sanitize to a usable image name
    exit /b 1
)

echo.
echo Registry choice
echo   1 - AWS ECR (target platform)
echo   2 - Docker Hub
set /p REG_CHOICE="Select 1 or 2 (default 1): "
if "!REG_CHOICE!"=="" set "REG_CHOICE=1"

set "REGISTRY_URL="
set "IMAGE_FQN="

if "!REG_CHOICE!"=="1" (
    set /p AWS_REGION="Enter AWS region (default us-east-1): "
    if "!AWS_REGION!"=="" set "AWS_REGION=us-east-1"
    set /p ECR_REPO="Enter ECR repository name (default !IMAGE_NAME!): "
    if "!ECR_REPO!"=="" set "ECR_REPO=!IMAGE_NAME!"
    echo Resolving AWS account id
    aws sts get-caller-identity --query Account --output text > "%TEMP%\account_id.tmp"
    if !ERRORLEVEL! neq 0 (
        echo Failed to resolve the AWS account id
        exit /b 1
    )
    set /p ACCOUNT_ID=< "%TEMP%\account_id.tmp"
    del /q "%TEMP%\account_id.tmp"
    set "REGISTRY_URL=!ACCOUNT_ID!.dkr.ecr.!AWS_REGION!.amazonaws.com"
    echo Registry URL - !REGISTRY_URL!
) else (
    if "!REG_CHOICE!"=="2" (
        set /p DOCKER_USERNAME="Enter Docker Hub username: "
        if "!DOCKER_USERNAME!"=="" (
            echo Docker Hub username is required
            exit /b 1
        )
        set /p DOCKER_PASSWORD="Enter Docker Hub password or access token: "
        if "!DOCKER_PASSWORD!"=="" (
            echo Docker Hub password or access token is required
            exit /b 1
        )
        set /p DOCKER_REPO="Enter Docker Hub repository name (default !IMAGE_NAME!): "
        if "!DOCKER_REPO!"=="" set "DOCKER_REPO=!IMAGE_NAME!"
    ) else (
        echo Invalid registry choice
        exit /b 1
    )
)

set /p IMAGE_TAG="Enter image tag (default latest): "
if "!IMAGE_TAG!"=="" set "IMAGE_TAG=latest"

powershell -NoProfile -Command "Write-Output (('%IMAGE_TAG%'.ToLower()) -replace '[^a-z0-9._-]','-' -replace '-+','-' -replace '^-+','' -replace '-+$','')" > "%TEMP%\sanitize_tag.tmp"
set /p IMAGE_TAG=< "%TEMP%\sanitize_tag.tmp"
del /q "%TEMP%\sanitize_tag.tmp"

if "!IMAGE_TAG!"=="" (
    echo Image tag did not sanitize to a usable value
    exit /b 1
)

if "!REG_CHOICE!"=="1" (
    set "IMAGE_FQN=!REGISTRY_URL!/!ECR_REPO!"
) else (
    set "IMAGE_FQN=!DOCKER_USERNAME!/!DOCKER_REPO!"
)

echo.
echo Building %IMAGE_FQN% with tag !IMAGE_TAG!

if "!REG_CHOICE!"=="1" (
    aws ecr get-login-password --region !AWS_REGION! | docker login --username AWS --password-stdin !REGISTRY_URL!
    if !ERRORLEVEL! neq 0 (
        echo ECR login failed
        exit /b 1
    )
    aws ecr describe-repositories --repository-names !ECR_REPO! --region !AWS_REGION! >nul 2>&1
    if !ERRORLEVEL! neq 0 (
        echo Creating ECR repository !ECR_REPO!
        aws ecr create-repository --repository-name !ECR_REPO! --region !AWS_REGION!
        if !ERRORLEVEL! neq 0 (
            echo ECR repository creation failed
            exit /b 1
        )
    )
) else (
    echo !DOCKER_PASSWORD! | docker login --username !DOCKER_USERNAME! --password-stdin
    if !ERRORLEVEL! neq 0 (
        echo Docker Hub login failed
        exit /b 1
    )
)

docker build -f Dockerfile -t %IMAGE_FQN%:%IMAGE_TAG% .
if !ERRORLEVEL! neq 0 (echo Docker build failed & exit /b 1)

echo Pushing %IMAGE_FQN% with tag !IMAGE_TAG!

docker push %IMAGE_FQN%:%IMAGE_TAG%
if !ERRORLEVEL! neq 0 (echo Docker push failed & exit /b 1)

echo Push completed
