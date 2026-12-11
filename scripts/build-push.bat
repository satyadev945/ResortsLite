@echo off & setlocal enabledelayedexpansion
rem Builds the resortslite image and pushes it to Azure ACR or Docker Hub.
rem Run from the repository root: scripts\build-push.bat

set "PROJECT_NAME=resortslite"
set "IMAGE_NAME=%PROJECT_NAME%"

echo === Build and push !IMAGE_NAME! ===
echo Select the registry
echo   1. Azure Container Registry - ACR
echo   2. Docker Hub
set /p REGISTRY_CHOICE="Enter 1 or 2: "

if "!REGISTRY_CHOICE!"=="1" (
    set /p ACR_NAME="Enter the ACR name - without .azurecr.io: "
    if "!ACR_NAME!"=="" (
        echo ACR name is required
        exit /b 1
    )
    set "REGISTRY=!ACR_NAME!.azurecr.io"
) else if "!REGISTRY_CHOICE!"=="2" (
    set /p DOCKER_USERNAME="Enter your Docker Hub username: "
    set /p DOCKER_PASSWORD="Enter your Docker Hub password or access token: "
    if "!DOCKER_USERNAME!"=="" (
        echo Docker Hub username is required
        exit /b 1
    )
    set "REGISTRY=!DOCKER_USERNAME!"
) else (
    echo Invalid choice
    exit /b 1
)

set /p IMAGE_TAG="Enter IMAGE_TAG - press Enter for latest: "
set "RAW_TAG=!IMAGE_TAG!"
set "IMAGE_TAG="
if defined RAW_TAG (
    set "SAN_TAG_IN=!RAW_TAG!"
    powershell -NoProfile -Command "$t=$env:SAN_TAG_IN.ToLower(); $t=[regex]::Replace($t,'[^a-z0-9._-]+','-'); $t=$t.Trim('-','.'); Set-Content -Path $env:TEMP\resortslite-tag.txt -Value $t -NoNewline"
    if !ERRORLEVEL! neq 0 (
        echo Tag sanitizing failed
        exit /b 1
    )
    set /p IMAGE_TAG=<"%TEMP%\resortslite-tag.txt"
    del "%TEMP%\resortslite-tag.txt"
)
if "!IMAGE_TAG!"=="" set "IMAGE_TAG=latest"

set "FULL_IMAGE_NAME=!REGISTRY!/!IMAGE_NAME!:!IMAGE_TAG!"
echo Image !FULL_IMAGE_NAME!

echo Building the Docker image...
docker build -f Dockerfile -t !FULL_IMAGE_NAME! .
if !ERRORLEVEL! neq 0 (
    echo Docker build failed
    exit /b 1
)

if "!REGISTRY_CHOICE!"=="1" (
    echo Logging in to Azure ACR...
    az acr login --name !ACR_NAME!
    if !ERRORLEVEL! neq 0 (
        echo ACR login failed
        exit /b 1
    )
) else (
    echo Logging in to Docker Hub...
    echo !DOCKER_PASSWORD! | docker login --username !DOCKER_USERNAME! --password-stdin
    if !ERRORLEVEL! neq 0 (
        echo Docker login failed
        exit /b 1
    )
)

echo Pushing !FULL_IMAGE_NAME!...
docker push !FULL_IMAGE_NAME!
if !ERRORLEVEL! neq 0 (
    echo Docker push failed
    exit /b 1
)
echo Push finished for !FULL_IMAGE_NAME!
endlocal
