@echo off
setlocal enabledelayedexpansion
rem Builds the Docker image of Mono-Jav-Mqqsl-db-3 and pushes it to AWS ECR or Docker Hub.
rem Run from the repository root with scripts\build-push.bat

set "PROJECT_NAME=Mono-Jav-Mqqsl-db-3"
set "IMAGE_NAME=mono-jav-mqqsl-db-3"
set "TMP_FILE=%TEMP%\mono-jav-mqqsl-db-3-tag.txt"

echo === Build and push for !IMAGE_NAME! ===

where docker >nul 2>&1
if !ERRORLEVEL! neq 0 (echo ERROR docker is not installed & exit /b 1)

echo Select the registry
echo   1. AWS ECR
echo   2. Docker Hub
set "REGISTRY_CHOICE="
set /p REGISTRY_CHOICE="Enter 1 or 2: "

if "!REGISTRY_CHOICE!"=="1" goto ecr_details
if "!REGISTRY_CHOICE!"=="2" goto hub_details
echo ERROR invalid choice, enter 1 or 2
exit /b 1

:ecr_details
where aws >nul 2>&1
if !ERRORLEVEL! neq 0 (echo ERROR the AWS CLI is not installed & exit /b 1)
set /p AWS_REGION="Enter the AWS region (for example us-east-1): "
set /p AWS_ACCOUNT_ID="Enter the AWS account ID: "
set "ECR_REPO="
set /p ECR_REPO="Enter the ECR repository name (press Enter for !IMAGE_NAME!): "
if "!ECR_REPO!"=="" set "ECR_REPO=!IMAGE_NAME!"
set "REGISTRY_URL=!AWS_ACCOUNT_ID!.dkr.ecr.!AWS_REGION!.amazonaws.com"
set "IMAGE_BASE=!REGISTRY_URL!/!ECR_REPO!"
goto ask_tag

:hub_details
set /p DOCKER_USERNAME="Enter your Docker Hub username: "
set /p DOCKER_PASSWORD="Enter your Docker Hub password or access token: "
set "DOCKER_REPO="
set /p DOCKER_REPO="Enter the repository name (press Enter for !IMAGE_NAME!): "
if "!DOCKER_REPO!"=="" set "DOCKER_REPO=!IMAGE_NAME!"
set "IMAGE_BASE=!DOCKER_USERNAME!/!DOCKER_REPO!"
goto ask_tag

:ask_tag
set "IMAGE_TAG="
set /p IMAGE_TAG="Enter IMAGE_TAG (press Enter for latest): "
set "CLEAN_TAG="
if not "!IMAGE_TAG!"=="" (
  powershell -NoProfile -Command "$t = '!IMAGE_TAG!'.ToLower() -replace '[^a-z0-9._-]+','-'; $t.Trim('-')" > "!TMP_FILE!"
  set /p CLEAN_TAG=<"!TMP_FILE!"
  del "!TMP_FILE!" >nul 2>&1
)
if "!CLEAN_TAG!"=="" set "CLEAN_TAG=latest"
set "IMAGE_TAG=!CLEAN_TAG!"

echo Building image !IMAGE_BASE!, tag !IMAGE_TAG!
docker build -f Dockerfile -t "!IMAGE_BASE!:!IMAGE_TAG!" .
if !ERRORLEVEL! neq 0 (echo Docker build failed & exit /b 1)
echo Build finished

if "!REGISTRY_CHOICE!"=="1" goto ecr_login
echo Logging in to Docker Hub
echo !DOCKER_PASSWORD! | docker login --username !DOCKER_USERNAME! --password-stdin
if !ERRORLEVEL! neq 0 (echo Docker Hub login failed & exit /b 1)
goto push_image

:ecr_login
echo Logging in to AWS ECR
aws ecr get-login-password --region !AWS_REGION! | docker login --username AWS --password-stdin !REGISTRY_URL!
if !ERRORLEVEL! neq 0 (echo ECR login failed & exit /b 1)
aws ecr describe-repositories --repository-names !ECR_REPO! --region !AWS_REGION! >nul 2>&1
if !ERRORLEVEL! neq 0 (echo Creating ECR repository... & aws ecr create-repository --repository-name !ECR_REPO! --region !AWS_REGION!)
if !ERRORLEVEL! neq 0 (echo ECR repository creation failed & exit /b 1)

:push_image
echo Pushing image
docker push "!IMAGE_BASE!:!IMAGE_TAG!"
if !ERRORLEVEL! neq 0 (echo Docker push failed & exit /b 1)

echo Done. Image pushed as !IMAGE_BASE! with tag !IMAGE_TAG!
echo Use this image URI with scripts\deploy-image.bat
endlocal
