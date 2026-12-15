@echo off
setlocal enabledelayedexpansion

echo ResdpMono image build and push
echo Select a registry
echo 1. AWS ECR (AWS EKS)
echo 2. Docker Hub
set /p REGISTRY_CHOICE="Enter choice (1 or 2): "
if "!REGISTRY_CHOICE!"=="1" goto ecr
if "!REGISTRY_CHOICE!"=="2" goto dockerhub
echo Invalid choice - !REGISTRY_CHOICE!
exit /b 1

:ecr
set /p AWS_REGION="Enter AWS region: "
set /p REGISTRY_URL="Enter ECR registry URL: "
set /p ECR_REPO="Enter ECR repository name (press Enter for default): "
if "!ECR_REPO!"=="" set "ECR_REPO=resdpmono"
set "FULL_IMAGE_NAME=!REGISTRY_URL!/!ECR_REPO!"
goto buildready

:dockerhub
set /p DOCKER_USERNAME="Enter Docker Hub username: "
set /p DOCKER_PASSWORD="Enter Docker Hub password or access token: "
set /p DOCKER_REPO_RAW="Enter Docker Hub repository path (press Enter for default): "
if "!DOCKER_REPO_RAW!"=="" set "DOCKER_REPO_RAW=!DOCKER_USERNAME!/resdpmono"
set "FULL_IMAGE_NAME=!DOCKER_REPO_RAW!"

:buildready
set /p RAW_TAG="Enter image tag (press Enter for latest): "
set "RAW_TAG_IN=!RAW_TAG!"
powershell -NoProfile -Command "$t = $env:RAW_TAG_IN.ToLower() -replace '[^a-z0-9]+','-' -replace '^-+|-+$',''; if ($t -eq '') { $t = 'latest' }; Write-Host $t" > "%TEMP%\resdpmono_tag.tmp"
set /p IMAGE_TAG=< "%TEMP%\resdpmono_tag.tmp"
del /q "%TEMP%\resdpmono_tag.tmp" 2>nul
set "FULL_IMAGE_NAME=!FULL_IMAGE_NAME!:!IMAGE_TAG!"

echo Building image !FULL_IMAGE_NAME! ...
docker build -f Dockerfile -t !FULL_IMAGE_NAME! .
if !ERRORLEVEL! neq 0 (
  echo Docker build failed
  exit /b 1
)

if "!REGISTRY_CHOICE!"=="1" goto ecr_login
goto dockerhub_login

:ecr_login
echo Logging in to AWS ECR ...
aws ecr get-login-password --region !AWS_REGION! | docker login --username AWS --password-stdin !REGISTRY_URL!
if !ERRORLEVEL! neq 0 (
  echo ECR login failed
  exit /b 1
)
echo Checking whether repository exists ...
aws ecr describe-repositories --repository-names !ECR_REPO! --region !AWS_REGION! >nul 2>&1
if !ERRORLEVEL! neq 0 (
  echo Creating ECR repository ...
  aws ecr create-repository --repository-name !ECR_REPO! --region !AWS_REGION!
)
goto push

:dockerhub_login
echo Logging in to Docker Hub ...
echo !DOCKER_PASSWORD! | docker login --username !DOCKER_USERNAME! --password-stdin
if !ERRORLEVEL! neq 0 (
  echo Docker Hub login failed
  exit /b 1
)

:push
echo Pushing image !FULL_IMAGE_NAME! ...
docker push !FULL_IMAGE_NAME!
if !ERRORLEVEL! neq 0 (
  echo Docker push failed
  exit /b 1
)

echo Done - Image !FULL_IMAGE_NAME!
