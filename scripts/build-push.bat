@echo off
setlocal enabledelayedexpansion
rem Builds the application image and pushes it to Google Artifact Registry or Docker Hub.
rem Run from the repository root: scripts\build-push.bat

set "PROJECT_NAME=Mono-Jav-Mqqsl-db-er3"
set "TMP_OUT=%TEMP%\build-push-name.txt"
powershell -NoProfile -Command "('%PROJECT_NAME%'.ToLower() -replace '[^a-z0-9]+','-').Trim('-')" > "!TMP_OUT!"
set /p IMAGE_NAME=<"!TMP_OUT!"
if "!IMAGE_NAME!"=="" set "IMAGE_NAME=mono-jav-mqqsl-db-er3"

echo === Build and push !IMAGE_NAME! ===

if not exist Dockerfile (
    echo Dockerfile not found. Run this script from the repository root.
    exit /b 1
)

echo Select the registry:
echo   1. Google Artifact Registry - GCP GKE
echo   2. Docker Hub
set /p REGISTRY_CHOICE="Enter 1 or 2 "

if "!REGISTRY_CHOICE!"=="1" (
    set /p GCP_PROJECT="Enter the GCP project ID "
    set /p GCP_REGION="Enter the Artifact Registry region, for example us-central1 "
    set /p GCP_REPO="Enter the Artifact Registry repository name "
) else if "!REGISTRY_CHOICE!"=="2" (
    set /p DOCKER_USERNAME="Enter the Docker Hub username "
    set /p DOCKER_PASSWORD="Enter the Docker Hub password or access token "
) else (
    echo Invalid choice
    exit /b 1
)

set /p IMAGE_TAG="Enter IMAGE_TAG (press Enter for latest) "
if "!IMAGE_TAG!"=="" (
    set "IMAGE_TAG=latest"
) else (
    set "RAW_TAG=!IMAGE_TAG!"
    powershell -NoProfile -Command "($env:RAW_TAG.ToLower() -replace '[^a-z0-9._-]+','-').Trim('-')" > "!TMP_OUT!"
    set /p IMAGE_TAG=<"!TMP_OUT!"
)
if "!IMAGE_TAG!"=="" set "IMAGE_TAG=latest"

if "!REGISTRY_CHOICE!"=="1" (
    set "FULL_IMAGE_NAME=!GCP_REGION!-docker.pkg.dev/!GCP_PROJECT!/!GCP_REPO!/!IMAGE_NAME!:!IMAGE_TAG!"
) else (
    set "FULL_IMAGE_NAME=!DOCKER_USERNAME!/!IMAGE_NAME!:!IMAGE_TAG!"
)

echo Image is !FULL_IMAGE_NAME!

echo Step 1 of 3 - building the image
docker build -f Dockerfile -t !FULL_IMAGE_NAME! .
if !ERRORLEVEL! neq 0 (
    echo Docker build failed
    exit /b 1
)

echo Step 2 of 3 - logging in to the registry
if "!REGISTRY_CHOICE!"=="1" (
    gcloud auth login
    if !ERRORLEVEL! neq 0 (
        echo gcloud auth failed
        exit /b 1
    )
    gcloud config set project !GCP_PROJECT!
    gcloud auth configure-docker !GCP_REGION!-docker.pkg.dev
    if !ERRORLEVEL! neq 0 (
        echo Artifact Registry login failed
        exit /b 1
    )
) else (
    echo !DOCKER_PASSWORD! | docker login --username !DOCKER_USERNAME! --password-stdin
    if !ERRORLEVEL! neq 0 (
        echo Docker Hub login failed
        exit /b 1
    )
)

echo Step 3 of 3 - pushing the image
docker push !FULL_IMAGE_NAME!
if !ERRORLEVEL! neq 0 (
    echo Docker push failed
    exit /b 1
)

echo Done. Image pushed !FULL_IMAGE_NAME!
del "!TMP_OUT!" 2>nul
echo Use this image URI when deploy-image.bat asks for it.
endlocal
