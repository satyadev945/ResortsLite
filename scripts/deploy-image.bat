@echo off
setlocal enabledelayedexpansion
rem Despliega la imagen de Mono-orc2 en AWS EKS con kubectl.
rem Ejecutar desde la raiz del repositorio: scripts\deploy-image.bat

set "APP_NAME=mono-orc2"
set "NAMESPACE=mono-orc2"
set "TMP_OUT=%TEMP%\mono-orc2-deploy.txt"

echo === Despliegue de !APP_NAME! en AWS EKS ===

where aws >nul 2>&1
if !ERRORLEVEL! neq 0 (
  echo ERROR - AWS CLI no esta instalado
  exit /b 1
)
where kubectl >nul 2>&1
if !ERRORLEVEL! neq 0 (
  echo ERROR - kubectl no esta instalado
  exit /b 1
)

set /p AWS_REGION="Region de AWS (ej. us-east-1): "
set /p CLUSTER_NAME="Nombre del cluster EKS: "
set /p IMAGE_URI="URI completo de la imagen (registro/repositorio y tag): "

if "!AWS_REGION!"=="" (
  echo ERROR - la region es obligatoria
  exit /b 1
)
if "!CLUSTER_NAME!"=="" (
  echo ERROR - el cluster es obligatorio
  exit /b 1
)
if "!IMAGE_URI!"=="" (
  echo ERROR - la imagen es obligatoria
  exit /b 1
)

set "SPRING_PROFILES_ACTIVE="
set "SPRING_DATASOURCE_URL="
set "SPRING_DATASOURCE_USERNAME="
set "APP_PAYMENT_ENDPOINT="
set "APP_INVENTORY_ENDPOINT="
set "APP_NOTIFICATION_ENDPOINT="
set /p SPRING_PROFILES_ACTIVE="Enter value for SPRING_PROFILES_ACTIVE (or press Enter to skip): "
if "!SPRING_PROFILES_ACTIVE!"=="" set "SPRING_PROFILES_ACTIVE=prod"
set /p SPRING_DATASOURCE_URL="Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): "
if "!SPRING_DATASOURCE_URL!"=="" set "SPRING_DATASOURCE_URL=jdbc:oracle:thin:@db-prod.resorts-internal.com:1521:ORCL"
set /p SPRING_DATASOURCE_USERNAME="Enter value for SPRING_DATASOURCE_USERNAME (or press Enter to skip): "
if "!SPRING_DATASOURCE_USERNAME!"=="" set "SPRING_DATASOURCE_USERNAME=admin"
set /p APP_PAYMENT_ENDPOINT="Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): "
if "!APP_PAYMENT_ENDPOINT!"=="" set "APP_PAYMENT_ENDPOINT=http://payment-svc.internal:9090/charge"
set /p APP_INVENTORY_ENDPOINT="Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): "
if "!APP_INVENTORY_ENDPOINT!"=="" set "APP_INVENTORY_ENDPOINT=http://inventory-svc.internal:8081/rooms"
set /p APP_NOTIFICATION_ENDPOINT="Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): "
if "!APP_NOTIFICATION_ENDPOINT!"=="" set "APP_NOTIFICATION_ENDPOINT=http://notify.internal:7070/send"

rem La contrasena se lee sin eco con PowerShell
powershell -NoProfile -Command "$s = Read-Host 'Enter value for DB_PASSWORD (input hidden)' -AsSecureString; $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s); [IO.File]::WriteAllText($env:TMP_OUT, [Runtime.InteropServices.Marshal]::PtrToStringAuto($b))"
set "DB_PASSWORD="
set /p DB_PASSWORD=<"!TMP_OUT!"
del "!TMP_OUT!" >nul 2>&1
if "!DB_PASSWORD!"=="" (
  echo ERROR - DB_PASSWORD es obligatorio
  exit /b 1
)

echo [1/6] Configurando kubectl para el cluster !CLUSTER_NAME!...
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (
  echo ERROR - no se pudo configurar kubectl
  exit /b 1
)
kubectl cluster-info
if !ERRORLEVEL! neq 0 exit /b 1

echo [2/6] Aplicando namespace.yaml...
kubectl apply -f kubernetes\namespace.yaml
if !ERRORLEVEL! neq 0 (
  echo ERROR - fallo al crear el namespace
  exit /b 1
)

echo [3/6] Creando el Secret !APP_NAME!-secrets...
kubectl create secret generic !APP_NAME!-secrets -n !NAMESPACE! --from-literal=DB_PASSWORD=!DB_PASSWORD! --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (
  echo ERROR - fallo al crear el Secret
  exit /b 1
)

echo [4/6] Preparando deployment.yaml...
copy /y kubernetes\deployment.yaml "!TEMP!\mono-orc2-deployment.yaml.orig" >nul
powershell -NoProfile -Command "$p='kubernetes\deployment.yaml'; $c=[IO.File]::ReadAllText($p); foreach ($n in 'IMAGE_URI','NAMESPACE','SPRING_PROFILES_ACTIVE','SPRING_DATASOURCE_URL','SPRING_DATASOURCE_USERNAME','APP_PAYMENT_ENDPOINT','APP_INVENTORY_ENDPOINT','APP_NOTIFICATION_ENDPOINT') { $c=$c.Replace('{{'+$n+'}}', [Environment]::GetEnvironmentVariable($n)) }; [IO.File]::WriteAllText($p,$c)"
if !ERRORLEVEL! neq 0 (
  echo ERROR - fallo al preparar deployment.yaml
  copy /y "!TEMP!\mono-orc2-deployment.yaml.orig" kubernetes\deployment.yaml >nul
  exit /b 1
)

echo [5/6] Aplicando deployment, service e ingress...
kubectl apply -f kubernetes\deployment.yaml
set "APPLY_RESULT=!ERRORLEVEL!"
copy /y "!TEMP!\mono-orc2-deployment.yaml.orig" kubernetes\deployment.yaml >nul
del "!TEMP!\mono-orc2-deployment.yaml.orig" >nul 2>&1
if !APPLY_RESULT! neq 0 (
  echo ERROR - fallo al aplicar deployment.yaml
  exit /b 1
)
kubectl apply -f kubernetes\service.yaml
if !ERRORLEVEL! neq 0 (
  echo ERROR - fallo al aplicar service.yaml
  exit /b 1
)
kubectl apply -f kubernetes\ingress.yaml
if !ERRORLEVEL! neq 0 (
  echo ERROR - fallo al aplicar ingress.yaml
  exit /b 1
)

echo [6/6] Esperando el rollout...
kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE! --timeout=300s
if !ERRORLEVEL! neq 0 (
  echo ERROR - el rollout fallo
  echo Rollback con kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
  echo Diagnostico con kubectl describe pods -n !NAMESPACE!
  exit /b 1
)

kubectl get pods,svc,ingress -n !NAMESPACE!

set "INGRESS_HOST="
kubectl get ingress !APP_NAME!-ingress -n !NAMESPACE! -o jsonpath="{.status.loadBalancer.ingress[0].hostname}" > "!TMP_OUT!" 2>nul
set /p INGRESS_HOST=<"!TMP_OUT!"
del "!TMP_OUT!" >nul 2>&1
if not "!INGRESS_HOST!"=="" (
  echo URL de la aplicacion http://!INGRESS_HOST!
) else (
  echo El ALB aun no tiene direccion. Consulte luego kubectl get ingress -n !NAMESPACE!
)

echo Despliegue completado.
echo Para volver a la version anterior use kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
endlocal
