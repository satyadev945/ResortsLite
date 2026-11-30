@echo off
setlocal enabledelayedexpansion
rem Builds the application image and pushes it to Google Artifact Registry or Docker Hub.
rem Run from the repository root with scripts\build-push.bat

set PROJECT_NAME=Mono-Jav-Mqqsl-db-e1
set "TMP_FILE=%TEMP%\build-push-%RANDOM%.txt"

powershell -NoProfile -Command "('%PROJECT_NAME%').ToLower() -replace '[^a-z0-9]+','-' -replace '^-+','' -replace '-+$',''" > "!TMP_FILE!"
set /p IMAGE_NAME=<"!TMP_FILE!"
powershell -NoProfile -Command "[string][char]58" > "!TMP_FILE!"
set /p COLON=<"!TMP_FILE!"

echo === Build and push of !IMAGE_NAME! ===

where docker >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo ERROR docker is not installed or not in the PATH
    del "!TMP_FILE!" >nul 2>&1
    exit /b 1
)

echo Select the registry
echo   1. Google Artifact Registry (GCP GKE)
echo   2. Docker Hub
set /p REGISTRY_CHOICE="Enter 1 or 2 "

if "!REGISTRY_CHOICE!"=="1" (
    where gcloud >nul 2>&1
    if !ERRORLEVEL! neq 0 (
        echo ERROR gcloud is not installed or not in the PATH
        del "!TMP_FILE!" >nul 2>&1
        exit /b 1
    )
    set /p GCP_PROJECT="Enter the GCP project ID "
    set /p GCP_REGION="Enter the Artifact Registry region (for example us-central1) "
    set /p AR_REPO="Enter the Artifact Registry repository name "
    if "!GCP_PROJECT!"=="" (echo ERROR project ID is required & exit /b 1)
    if "!GCP_REGION!"=="" (echo ERROR region is required & exit /b 1)
    if "!AR_REPO!"=="" (echo ERROR repository is required & exit /b 1)
    set REGISTRY=!GCP_REGION!-docker.pkg.dev/!GCP_PROJECT!/!AR_REPO!
) else if "!REGISTRY_CHOICE!"=="2" (
    set /p DOCKER_USERNAME="Enter your Docker Hub username "
    set /p DOCKER_PASSWORD="Enter your Docker Hub password or access token "
    if "!DOCKER_USERNAME!"=="" (echo ERROR Docker Hub username is required & exit /b 1)
    if "!DOCKER_PASSWORD!"=="" (echo ERROR Docker Hub password is required & exit /b 1)
    set REGISTRY=!DOCKER_USERNAME!
) else (
    echo ERROR invalid choice, enter 1 or 2
    exit /b 1
)

set /p IMAGE_TAG="Enter the image tag (press Enter for latest) "
if "!IMAGE_TAG!"=="" set IMAGE_TAG=latest
set "RAW_TAG=!IMAGE_TAG!"
powershell -NoProfile -Command "$t = $env:RAW_TAG -replace '[^A-Za-z0-9_.-]+','-' -replace '^-+','' -replace '-+$',''; if ($t -eq '') { $t = 'latest' }; $t" > "!TMP_FILE!"
set /p IMAGE_TAG=<"!TMP_FILE!"
del "!TMP_FILE!" >nul 2>&1

set FULL_IMAGE_NAME=!REGISTRY!/!IMAGE_NAME!!COLON!!IMAGE_TAG!
echo Image to build and push is !FULL_IMAGE_NAME!

if "!REGISTRY_CHOICE!"=="1" (
    echo Step 1 of 3 - Authenticating with Google Cloud
    call gcloud auth login
    if !ERRORLEVEL! neq 0 (echo Google Cloud login failed & exit /b 1)
    call gcloud config set project !GCP_PROJECT!
    if !ERRORLEVEL! neq 0 (echo Setting the GCP project failed & exit /b 1)
    call gcloud auth configure-docker !GCP_REGION!-docker.pkg.dev --quiet
    if !ERRORLEVEL! neq 0 (echo Artifact Registry login failed & exit /b 1)
) else (
    echo Step 1 of 3 - Logging in to Docker Hub
    echo !DOCKER_PASSWORD! | docker login --username !DOCKER_USERNAME! --password-stdin
    if !ERRORLEVEL! neq 0 (echo Docker Hub login failed & exit /b 1)
)

echo Step 2 of 3 - Building the image
docker build -f Dockerfile -t !FULL_IMAGE_NAME! .
if !ERRORLEVEL! neq 0 (echo Docker build failed & exit /b 1)

echo Step 3 of 3 - Pushing the image
docker push !FULL_IMAGE_NAME!
if !ERRORLEVEL! neq 0 (echo Docker push failed & exit /b 1)

echo Done. Pushed !FULL_IMAGE_NAME!
echo Use this image URI when deploy-image.bat asks for it.
endlocal
