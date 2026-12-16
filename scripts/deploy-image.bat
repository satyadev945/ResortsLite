@echo off
setlocal enabledelayedexpansion
rem Despliega la imagen de mup-orce en AWS EKS con kubectl.
rem Ejecutar desde la raiz del repositorio: scripts\deploy-image.bat

set "APP_NAME=mup-orce"
set "NAMESPACE=mup-orce"

where aws >nul 2>&1
if !ERRORLEVEL! neq 0 (echo Error AWS CLI no esta instalado & exit /b 1)
where kubectl >nul 2>&1
if !ERRORLEVEL! neq 0 (echo Error kubectl no esta instalado & exit /b 1)

set /p AWS_REGION="Region de AWS (por ejemplo us-east-1): "
set /p CLUSTER_NAME="Nombre del cluster EKS: "
set /p IMAGE_URI="URI completa de la imagen (registro/repositorio y tag): "
if "!AWS_REGION!"=="" (echo Region, cluster e imagen son obligatorios & exit /b 1)
if "!CLUSTER_NAME!"=="" (echo Region, cluster e imagen son obligatorios & exit /b 1)
if "!IMAGE_URI!"=="" (echo Region, cluster e imagen son obligatorios & exit /b 1)

set /p SPRING_PROFILES_ACTIVE="Enter value for SPRING_PROFILES_ACTIVE (or press Enter to skip): "
set /p SPRING_DATASOURCE_URL="Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): "
set /p SPRING_DATASOURCE_USERNAME="Enter value for SPRING_DATASOURCE_USERNAME (or press Enter to skip): "
set /p APP_PAYMENT_ENDPOINT="Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): "
set /p APP_INVENTORY_ENDPOINT="Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): "
set /p APP_NOTIFICATION_ENDPOINT="Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): "

rem La contrasena se lee sin eco con PowerShell
powershell -NoProfile -Command "$s=Read-Host 'Enter value for DB_PASSWORD (hidden)' -AsSecureString; $b=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($s); [Runtime.InteropServices.Marshal]::PtrToStringAuto($b) | Set-Content -Path $env:TEMP\mup-orce-pw.txt -NoNewline"
if !ERRORLEVEL! neq 0 (echo No se pudo leer DB_PASSWORD & exit /b 1)
set /p DB_PASSWORD=<"%TEMP%\mup-orce-pw.txt"
del "%TEMP%\mup-orce-pw.txt" >nul 2>&1
if "!DB_PASSWORD!"=="" (echo DB_PASSWORD es obligatorio & exit /b 1)

if "!SPRING_PROFILES_ACTIVE!"=="" set "SPRING_PROFILES_ACTIVE=prod"
if "!APP_PAYMENT_ENDPOINT!"=="" set "APP_PAYMENT_ENDPOINT=http://payment-svc.internal:9090/charge"
if "!APP_INVENTORY_ENDPOINT!"=="" set "APP_INVENTORY_ENDPOINT=http://inventory-svc.internal:8081/rooms"
if "!APP_NOTIFICATION_ENDPOINT!"=="" set "APP_NOTIFICATION_ENDPOINT=http://notify.internal:7070/send"
if "!SPRING_DATASOURCE_URL!"=="" (echo SPRING_DATASOURCE_URL y SPRING_DATASOURCE_USERNAME son obligatorios & exit /b 1)
if "!SPRING_DATASOURCE_USERNAME!"=="" (echo SPRING_DATASOURCE_URL y SPRING_DATASOURCE_USERNAME son obligatorios & exit /b 1)

echo Configurando kubectl para el cluster !CLUSTER_NAME! ...
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (echo No se pudo configurar kubectl & exit /b 1)
kubectl cluster-info
if !ERRORLEVEL! neq 0 (echo kubectl no alcanza el cluster & exit /b 1)

echo Aplicando el namespace ...
kubectl apply -f kubernetes\namespace.yaml
if !ERRORLEVEL! neq 0 (echo Error al aplicar namespace.yaml & exit /b 1)

echo Creando el Secret !APP_NAME!-secrets ...
kubectl create secret generic !APP_NAME!-secrets -n !NAMESPACE! "--from-literal=DB_PASSWORD=!DB_PASSWORD!" --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (echo Error al crear el Secret & exit /b 1)

echo Sustituyendo los marcadores de deployment.yaml ...
copy /y kubernetes\deployment.yaml "%TEMP%\mup-orce-deployment.orig" >nul
powershell -NoProfile -Command "$f='kubernetes\deployment.yaml'; $c=Get-Content -Raw $f; $c=$c.Replace('{{IMAGE_URI}}',$env:IMAGE_URI).Replace('{{NAMESPACE}}',$env:NAMESPACE).Replace('{{SPRING_PROFILES_ACTIVE}}',$env:SPRING_PROFILES_ACTIVE).Replace('{{SPRING_DATASOURCE_URL}}',$env:SPRING_DATASOURCE_URL).Replace('{{SPRING_DATASOURCE_USERNAME}}',$env:SPRING_DATASOURCE_USERNAME).Replace('{{APP_PAYMENT_ENDPOINT}}',$env:APP_PAYMENT_ENDPOINT).Replace('{{APP_INVENTORY_ENDPOINT}}',$env:APP_INVENTORY_ENDPOINT).Replace('{{APP_NOTIFICATION_ENDPOINT}}',$env:APP_NOTIFICATION_ENDPOINT); Set-Content -Path $f -Value $c -NoNewline"
if !ERRORLEVEL! neq 0 (echo Error al sustituir los marcadores & copy /y "%TEMP%\mup-orce-deployment.orig" kubernetes\deployment.yaml >nul & exit /b 1)

echo Aplicando deployment, service e ingress ...
kubectl apply -f kubernetes\deployment.yaml
set "DEPLOY_RC=!ERRORLEVEL!"
copy /y "%TEMP%\mup-orce-deployment.orig" kubernetes\deployment.yaml >nul
del "%TEMP%\mup-orce-deployment.orig" >nul 2>&1
if !DEPLOY_RC! neq 0 (echo Error al aplicar deployment.yaml & exit /b 1)
kubectl apply -f kubernetes\service.yaml
if !ERRORLEVEL! neq 0 (echo Error al aplicar service.yaml & exit /b 1)
kubectl apply -f kubernetes\ingress.yaml
if !ERRORLEVEL! neq 0 (echo Error al aplicar ingress.yaml & exit /b 1)

echo Esperando el despliegue ...
kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE! --timeout=300s
if !ERRORLEVEL! neq 0 (
  echo El despliegue ha fallado. Para volver a la version anterior
  echo   kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
  echo Para diagnosticar
  echo   kubectl describe pods -n !NAMESPACE!
  echo   kubectl logs deployment/!APP_NAME! -n !NAMESPACE!
  exit /b 1
)

kubectl get pods,svc,ingress -n !NAMESPACE!

echo URL de la aplicacion, direccion del ALB en la columna ADDRESS del ingress
kubectl get ingress !APP_NAME!-ingress -n !NAMESPACE! -o jsonpath="{.status.loadBalancer.ingress[0].hostname}"
echo.
echo Rollback si algo falla, kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
endlocal
