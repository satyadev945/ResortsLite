@echo off & setlocal enabledelayedexpansion
rem Builds the resortslite image and pushes it to Azure ACR or Docker Hub.
rem Run from the repository root with scripts\build-push.bat

set PROJECT_NAME=resortslite
powershell -NoProfile -Command "('!PROJECT_NAME!'.ToLower() -replace '[^a-z0-9]+','-').Trim('-')" > "%TEMP%\resortslite-name.txt"
set /p IMAGE_NAME=<"%TEMP%\resortslite-name.txt"
del "%TEMP%\resortslite-name.txt"

echo === Build and push !IMAGE_NAME! ===

where docker >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo ERROR docker is not installed or not in PATH
    exit /b 1
)

echo Select the registry
echo   1. Azure Container Registry (ACR)
echo   2. Docker Hub
set /p REGISTRY_CHOICE="Enter 1 or 2: "

if "!REGISTRY_CHOICE!"=="1" (
    where az >nul 2>&1
    if !ERRORLEVEL! neq 0 (
        echo ERROR the Azure CLI az is not installed or not in PATH
        exit /b 1
    )
    set /p ACR_NAME="Enter the ACR name without .azurecr.io: "
    if "!ACR_NAME!"=="" (
        echo ERROR the ACR name is required
        exit /b 1
    )
    set REGISTRY=!ACR_NAME!.azurecr.io
) else if "!REGISTRY_CHOICE!"=="2" (
    set /p DOCKER_USERNAME="Enter your Docker Hub username: "
    set /p DOCKER_PASSWORD="Enter your Docker Hub password or access token: "
    if "!DOCKER_USERNAME!"=="" (
        echo ERROR the Docker Hub username is required
        exit /b 1
    )
    if "!DOCKER_PASSWORD!"=="" (
        echo ERROR the Docker Hub password is required
        exit /b 1
    )
    set REGISTRY=!DOCKER_USERNAME!
) else (
    echo ERROR choose 1 or 2
    exit /b 1
)

set IMAGE_TAG=latest
set /p RAW_TAG="Enter IMAGE_TAG (press Enter for latest): "
if not "!RAW_TAG!"=="" (
    powershell -NoProfile -Command "('!RAW_TAG!'.ToLower() -replace '[^a-z0-9._-]+','-').Trim('-')" > "%TEMP%\resortslite-tag.txt"
    set SANITIZED_TAG=
    set /p SANITIZED_TAG=<"%TEMP%\resortslite-tag.txt"
    del "%TEMP%\resortslite-tag.txt"
    if not "!SANITIZED_TAG!"=="" set IMAGE_TAG=!SANITIZED_TAG!
)

set FULL_IMAGE_NAME=!REGISTRY!/!IMAGE_NAME!
echo Image to build and push !FULL_IMAGE_NAME! with tag !IMAGE_TAG!

echo Logging in to the registry...
if "!REGISTRY_CHOICE!"=="1" (
    az acr login --name !ACR_NAME!
    if !ERRORLEVEL! neq 0 (
        echo ACR login failed
        exit /b 1
    )
) else (
    echo !DOCKER_PASSWORD! | docker login --username !DOCKER_USERNAME! --password-stdin
    if !ERRORLEVEL! neq 0 (
        echo Docker login failed
        exit /b 1
    )
)
echo Login succeeded

echo Building the image...
docker build -f Dockerfile -t !FULL_IMAGE_NAME!:!IMAGE_TAG! .
if !ERRORLEVEL! neq 0 (
    echo Docker build failed
    exit /b 1
)
echo Build succeeded

echo Pushing the image...
docker push !FULL_IMAGE_NAME!:!IMAGE_TAG!
if !ERRORLEVEL! neq 0 (
    echo Docker push failed
    exit /b 1
)
echo Push succeeded

echo Done. Use the pushed image URI !FULL_IMAGE_NAME! with tag !IMAGE_TAG! for scripts\deploy-image.bat
endlocal
