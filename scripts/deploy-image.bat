@echo off
setlocal enabledelayedexpansion
rem Deploys the pushed image of Mono-Jav-Mqqsl-db-3 to AWS EKS with kubectl.
rem Run from the repository root with scripts\deploy-image.bat

set "APP_NAME=mono-jav-mqqsl-db-3"
set "NAMESPACE=mono-jav-mqqsl-db-3"
set "SECRET_NAME=mono-jav-mqqsl-db-3-secrets"
set "DEPLOYMENT_FILE=kubernetes\deployment.yaml"

where aws >nul 2>&1
if !ERRORLEVEL! neq 0 (echo ERROR the AWS CLI is not installed & exit /b 1)
where kubectl >nul 2>&1
if !ERRORLEVEL! neq 0 (echo ERROR kubectl is not installed & exit /b 1)

echo === Deploy !APP_NAME! to AWS EKS ===
set /p AWS_REGION="Enter the AWS region (for example us-east-1): "
set /p CLUSTER_NAME="Enter the EKS cluster name: "
set /p IMAGE_URI="Enter the image URI (registry/repository and tag): "
if "!AWS_REGION!"=="" (echo ERROR the region is required & exit /b 1)
if "!CLUSTER_NAME!"=="" (echo ERROR the cluster name is required & exit /b 1)
if "!IMAGE_URI!"=="" (echo ERROR the image URI is required & exit /b 1)

set "SPRING_DATASOURCE_URL="
set /p SPRING_DATASOURCE_URL="Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): "
set "DB_USERNAME="
set /p DB_USERNAME="Enter value for DB_USERNAME (or press Enter to skip): "
if "!DB_USERNAME!"=="" set "DB_USERNAME=admin"
set "REDIS_HOST="
set /p REDIS_HOST="Enter value for REDIS_HOST, the ElastiCache endpoint (required): "
if "!REDIS_HOST!"=="" (echo ERROR REDIS_HOST is required & exit /b 1)
set "REDIS_PORT="
set /p REDIS_PORT="Enter value for REDIS_PORT (or press Enter to skip): "
if "!REDIS_PORT!"=="" set "REDIS_PORT=6379"
set "REDIS_SSL="
set /p REDIS_SSL="Enter value for REDIS_SSL, true or false (or press Enter to skip): "
if "!REDIS_SSL!"=="" set "REDIS_SSL=false"
set "PAYMENT_API_URL="
set /p PAYMENT_API_URL="Enter value for PAYMENT_API_URL (or press Enter to skip): "

rem The credentials are asked without echo with PowerShell and kept in files that are deleted at the end
set "PW_FILE=%TEMP%\mono-jav-mqqsl-db-3-pw.txt"
powershell -NoProfile -Command "$s = Read-Host 'Enter the value of the credential DB_PASSWORD (not shown)' -AsSecureString; [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))" > "!PW_FILE!"
set "DB_PASSWORD="
set /p DB_PASSWORD=<"!PW_FILE!"
powershell -NoProfile -Command "$s = Read-Host 'Enter the value of the credential REDIS_PASSWORD (not shown, Enter for none)' -AsSecureString; [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))" > "!PW_FILE!"
set "REDIS_PASSWORD="
set /p REDIS_PASSWORD=<"!PW_FILE!"
del "!PW_FILE!" >nul 2>&1
if "!DB_PASSWORD!"=="" (echo ERROR DB_PASSWORD is required & exit /b 1)

echo Configuring kubectl for the cluster !CLUSTER_NAME!
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (echo ERROR aws eks update-kubeconfig failed & exit /b 1)
kubectl cluster-info
if !ERRORLEVEL! neq 0 (echo ERROR kubectl cannot reach the cluster & exit /b 1)

echo Applying the namespace
kubectl apply -f kubernetes\namespace.yaml
if !ERRORLEVEL! neq 0 (echo ERROR the namespace could not be applied & exit /b 1)

echo Creating the Secret !SECRET_NAME!
kubectl create secret generic !SECRET_NAME! -n !NAMESPACE! --from-literal=DB_PASSWORD="!DB_PASSWORD!" --from-literal=REDIS_PASSWORD="!REDIS_PASSWORD!" --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (echo ERROR the Secret could not be applied & exit /b 1)

echo Filling in the placeholders of the deployment
set "DEPLOY_TMP=%TEMP%\mono-jav-mqqsl-db-3-deployment.yaml"
powershell -NoProfile -Command "$db = $env:SPRING_DATASOURCE_URL; if ([string]::IsNullOrEmpty($db)) { $db = 'jdbc:sqlserver://db-prod.resorts-internal.com:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true' }; $pay = $env:PAYMENT_API_URL; if ([string]::IsNullOrEmpty($pay)) { $pay = 'http://payment-svc.internal:9090/payments/charge' }; $c = Get-Content -Raw '!DEPLOYMENT_FILE!'; $c = $c.Replace('{{IMAGE_URI}}', $env:IMAGE_URI).Replace('{{NAMESPACE}}', $env:NAMESPACE).Replace('{{SPRING_DATASOURCE_URL}}', $db).Replace('{{DB_USERNAME}}', $env:DB_USERNAME).Replace('{{REDIS_HOST}}', $env:REDIS_HOST).Replace('{{REDIS_PORT}}', $env:REDIS_PORT).Replace('{{REDIS_SSL}}', $env:REDIS_SSL).Replace('{{PAYMENT_API_URL}}', $pay); [IO.File]::WriteAllText('!DEPLOY_TMP!', $c)"
if !ERRORLEVEL! neq 0 (echo ERROR the placeholders could not be replaced & exit /b 1)

echo Applying the deployment, the service and the ingress
kubectl apply -f "!DEPLOY_TMP!"
set "APPLY_RESULT=!ERRORLEVEL!"
del "!DEPLOY_TMP!" >nul 2>&1
if !APPLY_RESULT! neq 0 (echo ERROR the deployment could not be applied & exit /b 1)
kubectl apply -f kubernetes\service.yaml
if !ERRORLEVEL! neq 0 (echo ERROR the service could not be applied & exit /b 1)
kubectl apply -f kubernetes\ingress.yaml
if !ERRORLEVEL! neq 0 (echo ERROR the ingress could not be applied & exit /b 1)

echo Waiting for the rollout
kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE! --timeout=300s
if !ERRORLEVEL! neq 0 (
  echo ERROR the rollout failed
  echo Roll back with kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
  echo Inspect with kubectl describe pods -n !NAMESPACE!
  exit /b 1
)

kubectl get pods,svc,ingress -n !NAMESPACE!
echo The application URL is the ADDRESS of the ingress above, and its health check is the path /actuator/health
kubectl get ingress !APP_NAME!-ingress -n !NAMESPACE! -o jsonpath="{.status.loadBalancer.ingress[0].hostname}"
echo.
echo Rollback if needed with kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
endlocal
