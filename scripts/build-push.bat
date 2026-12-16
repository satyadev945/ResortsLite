@echo off
setlocal enabledelayedexpansion
rem Construye la imagen de mup-orce y la sube a AWS ECR o Docker Hub.
rem Ejecutar desde la raiz del repositorio: scripts\build-push.bat

set "PROJECT_NAME=mup-orce"
rem Nombre ya saneado (minusculas, sin guiones en los extremos)
set "IMAGE_NAME=mup-orce"

echo Registro de destino
echo   1. AWS ECR
echo   2. Docker Hub
set /p REGISTRY_CHOICE="Elija el registro (1 o 2): "

if "!REGISTRY_CHOICE!"=="1" (
  set /p AWS_REGION="Region de AWS (por ejemplo us-east-1): "
  set /p AWS_ACCOUNT_ID="ID de la cuenta de AWS: "
  set /p ECR_REPO="Nombre del repositorio ECR (Enter para usar !IMAGE_NAME!): "
  if "!ECR_REPO!"=="" set "ECR_REPO=!IMAGE_NAME!"
  set "REGISTRY_URL=!AWS_ACCOUNT_ID!.dkr.ecr.!AWS_REGION!.amazonaws.com"
  set "REPO_PATH=!ECR_REPO!"
) else if "!REGISTRY_CHOICE!"=="2" (
  set /p DOCKER_USERNAME="Usuario de Docker Hub: "
  set /p DOCKER_PASSWORD="Contrasena o token de Docker Hub: "
  set /p DOCKER_REPO="Nombre del repositorio (Enter para usar !IMAGE_NAME!): "
  if "!DOCKER_REPO!"=="" set "DOCKER_REPO=!IMAGE_NAME!"
  set "REGISTRY_URL=docker.io"
  set "REPO_PATH=!DOCKER_USERNAME!/!DOCKER_REPO!"
) else (
  echo Opcion de registro no valida
  exit /b 1
)

set /p IMAGE_TAG="IMAGE_TAG (Enter para latest): "
if "!IMAGE_TAG!"=="" (
  set "IMAGE_TAG=latest"
) else (
  set "TAG_IN=!IMAGE_TAG!"
  powershell -NoProfile -Command "$t=($env:TAG_IN.ToLower() -replace '[^a-z0-9._-]+','-').Trim('-'); Set-Content -Path $env:TEMP\mup-orce-tag.txt -Value $t -NoNewline"
  if !ERRORLEVEL! neq 0 (echo Tag sanitizing failed & exit /b 1)
  set /p IMAGE_TAG=<"%TEMP%\mup-orce-tag.txt"
  del "%TEMP%\mup-orce-tag.txt" >nul 2>&1
  if "!IMAGE_TAG!"=="" set "IMAGE_TAG=latest"
)

set "FULL_IMAGE_NAME=!REGISTRY_URL!/!REPO_PATH!:!IMAGE_TAG!"

echo Construyendo la imagen !FULL_IMAGE_NAME! ...
docker build -f Dockerfile -t !FULL_IMAGE_NAME! .
if !ERRORLEVEL! neq 0 (echo Docker build failed & exit /b 1)

if "!REGISTRY_CHOICE!"=="1" (
  echo Iniciando sesion en AWS ECR ...
  aws ecr get-login-password --region !AWS_REGION! | docker login --username AWS --password-stdin !REGISTRY_URL!
  if !ERRORLEVEL! neq 0 (echo ECR login failed & exit /b 1)
  aws ecr describe-repositories --repository-names !ECR_REPO! --region !AWS_REGION! >nul 2>&1
  if !ERRORLEVEL! neq 0 (echo Creating ECR repository... & aws ecr create-repository --repository-name !ECR_REPO! --region !AWS_REGION!)
) else (
  echo Iniciando sesion en Docker Hub ...
  echo !DOCKER_PASSWORD! | docker login --username !DOCKER_USERNAME! --password-stdin
  if !ERRORLEVEL! neq 0 (echo Docker Hub login failed & exit /b 1)
)

echo Subiendo la imagen ...
docker push !FULL_IMAGE_NAME!
if !ERRORLEVEL! neq 0 (echo Docker push failed & exit /b 1)

echo Imagen publicada !FULL_IMAGE_NAME!
echo Use esta URI en scripts\deploy-image.bat
endlocal
