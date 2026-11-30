@echo off & setlocal enabledelayedexpansion
rem Builds the Docker image of Mono-Jav-Mqqsl-db-1 and pushes it to Azure ACR or Docker Hub.
rem Run from the repository root: scripts\build-push.bat

set "PROJECT_NAME=Mono-Jav-Mqqsl-db-1"

echo === Build and push for !PROJECT_NAME! ===
echo Select the registry
echo   1. Azure Container Registry (ACR)
echo   2. Docker Hub
set /p REGISTRY_CHOICE="Enter 1 or 2: "

if "!REGISTRY_CHOICE!"=="1" (
    set /p ACR_NAME="Enter the ACR name (without .azurecr.io): "
    if "!ACR_NAME!"=="" (
        echo The ACR name is required
        exit /b 1
    )
) else if "!REGISTRY_CHOICE!"=="2" (
    set /p DOCKER_USERNAME="Enter the Docker Hub username: "
    set /p DOCKER_PASSWORD="Enter the Docker Hub password or access token: "
    if "!DOCKER_USERNAME!"=="" (
        echo The Docker Hub username is required
        exit /b 1
    )
    if "!DOCKER_PASSWORD!"=="" (
        echo The Docker Hub password is required
        exit /b 1
    )
) else (
    echo Invalid choice
    exit /b 1
)

set /p IMAGE_TAG="Enter IMAGE_TAG (press Enter for latest): "

rem Names and tag are sanitized with PowerShell, which also writes the full image name to a temp file
set "NAME_FILE=%TEMP%\build-push-image-name.txt"
if exist "!NAME_FILE!" del "!NAME_FILE!"
powershell -NoProfile -Command "$n=([Environment]::GetEnvironmentVariable('PROJECT_NAME').ToLower() -replace '[^a-z0-9]+','-').Trim('-'); $t=([Environment]::GetEnvironmentVariable('IMAGE_TAG').ToLower() -replace '[^a-z0-9._-]+','-').Trim('-'); if (-not $t) { $t='latest' }; if ([Environment]::GetEnvironmentVariable('REGISTRY_CHOICE') -eq '1') { $r=[Environment]::GetEnvironmentVariable('ACR_NAME').ToLower() + '.azurecr.io' } else { $r=[Environment]::GetEnvironmentVariable('DOCKER_USERNAME').ToLower() }; Set-Content -NoNewline -Path ([Environment]::GetEnvironmentVariable('NAME_FILE')) -Value ($r + '/' + $n + [char]58 + $t)"
if !ERRORLEVEL! neq 0 (
    echo Could not build the image name
    exit /b 1
)
set /p FULL_IMAGE_NAME=<"!NAME_FILE!"
del "!NAME_FILE!"

echo Image to build !FULL_IMAGE_NAME!

echo Step 1 of 3 building the image
docker build -f Dockerfile -t !FULL_IMAGE_NAME! .
if !ERRORLEVEL! neq 0 (
    echo Docker build failed
    exit /b 1
)

echo Step 2 of 3 logging in to the registry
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

echo Step 3 of 3 pushing the image
docker push !FULL_IMAGE_NAME!
if !ERRORLEVEL! neq 0 (
    echo Docker push failed
    exit /b 1
)

echo Done. Image pushed !FULL_IMAGE_NAME!
echo Use this image URI when running scripts\deploy-image.bat
endlocal
