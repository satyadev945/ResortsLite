@echo off & setlocal enabledelayedexpansion
rem Builds the resmo image and pushes it to AWS ECR or Docker Hub.
rem Run from the repository root - scripts\build-push.bat

set "IMAGE_NAME=resmo"

echo === Build and push of !IMAGE_NAME! ===
echo Select the registry
echo   1. AWS ECR
echo   2. Docker Hub
set /p REGISTRY_CHOICE="Option (1 or 2): "

if "!REGISTRY_CHOICE!"=="1" (
    where aws >nul 2>&1
    if !ERRORLEVEL! neq 0 (
        echo The AWS CLI is required but not installed
        exit /b 1
    )
    set /p AWS_REGION="Enter AWS region (for example us-east-1): "
    set /p AWS_ACCOUNT_ID="Enter AWS account ID: "
    set /p ECR_REPO="Enter ECR repository name (Enter for resmo): "
    if "!ECR_REPO!"=="" set "ECR_REPO=!IMAGE_NAME!"
    powershell -NoProfile -Command "('!ECR_REPO!').ToLower() -replace '[^a-z0-9]+','-' -replace '^-+|-+$',''" > "%TEMP%\resmo_repo.txt"
    set /p ECR_REPO=<"%TEMP%\resmo_repo.txt"
    del "%TEMP%\resmo_repo.txt" >nul 2>&1
    set "REGISTRY_URL=!AWS_ACCOUNT_ID!.dkr.ecr.!AWS_REGION!.amazonaws.com"
    set "REPO_PATH=!ECR_REPO!"
) else if "!REGISTRY_CHOICE!"=="2" (
    set /p DOCKER_USERNAME="Enter Docker Hub username: "
    set /p DOCKER_PASSWORD="Enter Docker Hub password or token: "
    set /p DOCKER_REPO="Enter repository name (Enter for resmo): "
    if "!DOCKER_REPO!"=="" set "DOCKER_REPO=!IMAGE_NAME!"
    powershell -NoProfile -Command "('!DOCKER_REPO!').ToLower() -replace '[^a-z0-9]+','-' -replace '^-+|-+$',''" > "%TEMP%\resmo_repo.txt"
    set /p DOCKER_REPO=<"%TEMP%\resmo_repo.txt"
    del "%TEMP%\resmo_repo.txt" >nul 2>&1
    powershell -NoProfile -Command "('!DOCKER_USERNAME!').ToLower()" > "%TEMP%\resmo_user.txt"
    set /p DOCKER_USER_LOWER=<"%TEMP%\resmo_user.txt"
    del "%TEMP%\resmo_user.txt" >nul 2>&1
    set "REGISTRY_URL=docker.io"
    set "REPO_PATH=!DOCKER_USER_LOWER!/!DOCKER_REPO!"
) else (
    echo Invalid option
    exit /b 1
)

set /p IMAGE_TAG="Enter IMAGE_TAG (Enter for latest): "
if "!IMAGE_TAG!"=="" set "IMAGE_TAG=latest"
powershell -NoProfile -Command "('!IMAGE_TAG!') -replace '[^A-Za-z0-9_.-]+','-' -replace '^-+|-+$',''" > "%TEMP%\resmo_tag.txt"
set /p IMAGE_TAG=<"%TEMP%\resmo_tag.txt"
del "%TEMP%\resmo_tag.txt" >nul 2>&1
if "!IMAGE_TAG!"=="" set "IMAGE_TAG=latest"

powershell -NoProfile -Command "'!REGISTRY_URL!/!REPO_PATH!' + [char]58 + '!IMAGE_TAG!'" > "%TEMP%\resmo_full.txt"
set /p FULL_IMAGE_NAME=<"%TEMP%\resmo_full.txt"
del "%TEMP%\resmo_full.txt" >nul 2>&1

echo [1/3] Building image !FULL_IMAGE_NAME!
docker build -f Dockerfile -t !FULL_IMAGE_NAME! .
if !ERRORLEVEL! neq 0 (
    echo Docker build failed
    exit /b 1
)

echo [2/3] Logging in to the registry
if "!REGISTRY_CHOICE!"=="1" (
    aws ecr get-login-password --region !AWS_REGION! | docker login --username AWS --password-stdin !REGISTRY_URL!
    if !ERRORLEVEL! neq 0 (
        echo ECR login failed
        exit /b 1
    )
    aws ecr describe-repositories --repository-names !ECR_REPO! --region !AWS_REGION! >nul 2>&1
    if !ERRORLEVEL! neq 0 (
        echo Creating ECR repository...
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

echo [3/3] Pushing image !FULL_IMAGE_NAME!
docker push !FULL_IMAGE_NAME!
if !ERRORLEVEL! neq 0 (
    echo Docker push failed
    exit /b 1
)

echo Done. Image pushed to !FULL_IMAGE_NAME!
echo Use this image URI with scripts\deploy-image.bat
endlocal
