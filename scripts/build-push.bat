@echo off
setlocal enabledelayedexpansion
rem Construye la imagen de Mono-orc2 y la sube a AWS ECR o a Docker Hub.
rem Ejecutar desde la raiz del repositorio: scripts\build-push.bat

set "PROJECT_NAME=Mono-orc2"
set "TMP_OUT=%TEMP%\mono-orc2-sanitize.txt"
powershell -NoProfile -Command "[IO.File]::WriteAllText($env:TMP_OUT, (($env:PROJECT_NAME.ToLower() -replace '[^a-z0-9]+','-').Trim('-')))"
set "IMAGE_NAME="
set /p IMAGE_NAME=<"!TMP_OUT!"
if "!IMAGE_NAME!"=="" set "IMAGE_NAME=mono-orc2"

echo === Build y push de la imagen !IMAGE_NAME! ===

where docker >nul 2>&1
if !ERRORLEVEL! neq 0 (
  echo ERROR - docker no esta instalado
  exit /b 1
)

echo Seleccione el registro
echo   1. AWS ECR
echo   2. Docker Hub
set /p REGISTRY_CHOICE="Opcion (1 o 2): "

if "!REGISTRY_CHOICE!"=="1" (
  where aws >nul 2>&1
  if !ERRORLEVEL! neq 0 (
    echo ERROR - AWS CLI no esta instalado
    exit /b 1
  )
  set /p AWS_REGION="Region de AWS (ej. us-east-1): "
  set /p AWS_ACCOUNT_ID="ID de la cuenta de AWS (12 digitos): "
  set /p ECR_REPO="Nombre del repositorio ECR (Enter para usar !IMAGE_NAME!): "
  if "!ECR_REPO!"=="" set "ECR_REPO=!IMAGE_NAME!"
) else if "!REGISTRY_CHOICE!"=="2" (
  set /p DOCKER_USERNAME="Usuario de Docker Hub: "
  set /p DOCKER_PASSWORD="Contrasena o token de Docker Hub: "
  set /p DOCKER_REPO="Nombre del repositorio (Enter para usar !IMAGE_NAME!): "
  if "!DOCKER_REPO!"=="" set "DOCKER_REPO=!IMAGE_NAME!"
) else (
  echo ERROR - opcion no valida
  exit /b 1
)

set "IMAGE_TAG="
set /p IMAGE_TAG="IMAGE_TAG (Enter para latest): "
if "!IMAGE_TAG!"=="" (
  set "IMAGE_TAG=latest"
) else (
  set "RAW_TAG=!IMAGE_TAG!"
  powershell -NoProfile -Command "$t=(($env:RAW_TAG.ToLower() -replace '[^a-z0-9._-]+','-').Trim('-')); if ($t -eq '') { $t='latest' }; [IO.File]::WriteAllText($env:TMP_OUT, $t)"
  set /p IMAGE_TAG=<"!TMP_OUT!"
)
del "!TMP_OUT!" >nul 2>&1

if "!REGISTRY_CHOICE!"=="1" (
  set "REGISTRY_URL=!AWS_ACCOUNT_ID!.dkr.ecr.!AWS_REGION!.amazonaws.com"
  set "FULL_IMAGE_NAME=!REGISTRY_URL!/!ECR_REPO!:!IMAGE_TAG!"
) else (
  set "FULL_IMAGE_NAME=!DOCKER_USERNAME!/!DOCKER_REPO!:!IMAGE_TAG!"
)

echo Imagen !FULL_IMAGE_NAME!

echo [1/3] Construyendo la imagen...
docker build -f Dockerfile -t !FULL_IMAGE_NAME! .
if !ERRORLEVEL! neq 0 (
  echo Docker build failed
  exit /b 1
)

echo [2/3] Iniciando sesion en el registro...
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
    echo Docker login failed
    exit /b 1
  )
)

echo [3/3] Subiendo la imagen...
docker push !FULL_IMAGE_NAME!
if !ERRORLEVEL! neq 0 (
  echo Docker push failed
  exit /b 1
)

echo Imagen subida !FULL_IMAGE_NAME!
echo Use este URI en scripts\deploy-image.bat
endlocal
