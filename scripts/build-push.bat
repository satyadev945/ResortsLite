@echo off & setlocal enabledelayedexpansion

rem Builds the ResortsLite image and pushes it to Azure ACR or Docker Hub.
rem Run from the repository root with scripts\build-push.bat

set "PROJECT_NAME=ResortsLite"
set "TMP_OUT=%TEMP%\resortslite-build-push.txt"

powershell -NoProfile -Command "$n = ($env:PROJECT_NAME.ToLower() -replace '[^a-z0-9]+','-').Trim('-'); Set-Content -Path $env:TMP_OUT -Value $n -Encoding ASCII"
set /p IMAGE_NAME=<"!TMP_OUT!"

echo === Build and push for !IMAGE_NAME! ===

where docker >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo ERROR docker is not installed or not in PATH
    exit /b 1
)

echo Select the registry
echo   1. Azure Container Registry - ACR
echo   2. Docker Hub
set /p REGISTRY_CHOICE="Enter 1 or 2: "

if "!REGISTRY_CHOICE!"=="1" (
    where az >nul 2>&1
    if !ERRORLEVEL! neq 0 (
        echo ERROR the Azure CLI is not installed or not in PATH
        exit /b 1
    )
    set /p ACR_NAME="Enter the ACR name without .azurecr.io: "
    if "!ACR_NAME!"=="" (
        echo ERROR the ACR name is required
        exit /b 1
    )
    set "REGISTRY=!ACR_NAME!.azurecr.io"
    set "REPO=!IMAGE_NAME!"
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
    set "REGISTRY=docker.io"
    set "REPO_USER=!DOCKER_USERNAME!"
    powershell -NoProfile -Command "Set-Content -Path $env:TMP_OUT -Value ($env:REPO_USER.ToLower()) -Encoding ASCII"
    set /p REPO_USER=<"!TMP_OUT!"
    set "REPO=!REPO_USER!/!IMAGE_NAME!"
) else (
    echo ERROR invalid choice, enter 1 or 2
    exit /b 1
)

set /p IMAGE_TAG="Enter IMAGE_TAG, press Enter for latest: "
set "RAW_TAG=!IMAGE_TAG!"
powershell -NoProfile -Command "$t = ($env:RAW_TAG.ToLower() -replace '[^a-z0-9._-]+','-').Trim('-','.'); if ([string]::IsNullOrEmpty($t)) { $t = 'latest' }; Set-Content -Path $env:TMP_OUT -Value $t -Encoding ASCII"
set /p IMAGE_TAG=<"!TMP_OUT!"

powershell -NoProfile -Command "Set-Content -Path $env:TMP_OUT -Value ('{0}/{1}:{2}' -f $env:REGISTRY, $env:REPO, $env:IMAGE_TAG) -Encoding ASCII"
set /p FULL_IMAGE_NAME=<"!TMP_OUT!"
del "!TMP_OUT!" >nul 2>&1

echo Image is !FULL_IMAGE_NAME!

echo Building the image...
docker build -f Dockerfile -t "!FULL_IMAGE_NAME!" .
if !ERRORLEVEL! neq 0 (
    echo Docker build failed
    exit /b 1
)
echo Build finished.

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
        echo Docker Hub login failed
        exit /b 1
    )
)
echo Login succeeded.

echo Pushing the image...
docker push "!FULL_IMAGE_NAME!"
if !ERRORLEVEL! neq 0 (
    echo Docker push failed
    exit /b 1
)

echo === Done. Pushed !FULL_IMAGE_NAME! ===
echo Use this image URI with scripts\deploy-image.bat
endlocal
