@echo off & setlocal enabledelayedexpansion
rem Deploys the pushed image of m-mono-jv-mqs to AWS EKS with kubectl.
rem Run from the repository root with scripts\deploy-image.bat

set "APP_NAME=m-mono-jv-mqs"
set "NAMESPACE=m-mono-jv-mqs"
set "DEPLOYMENT_FILE=kubernetes\deployment.yaml"
set "DEPLOYMENT_BACKUP=%TEMP%\mmjm_deployment_backup.yaml"
set "TMP_SECRET=%TEMP%\mmjm_secret_input.txt"

where aws >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo Error the AWS CLI is required but was not found in PATH
    exit /b 1
)
where kubectl >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo Error kubectl is required but was not found in PATH
    exit /b 1
)

echo === Deploy !APP_NAME! to AWS EKS ===
set /p AWS_REGION="Enter the AWS region (for example us-east-1): "
set /p CLUSTER_NAME="Enter the EKS cluster name: "
set /p IMAGE_URI="Enter the image URI (registry/repository and tag): "

if not defined AWS_REGION (
    echo The region, the cluster name and the image URI are required
    exit /b 1
)
if not defined CLUSTER_NAME (
    echo The region, the cluster name and the image URI are required
    exit /b 1
)
if not defined IMAGE_URI (
    echo The region, the cluster name and the image URI are required
    exit /b 1
)

set /p SPRING_DATASOURCE_URL="Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): "
set /p SPRING_DATASOURCE_USERNAME="Enter value for SPRING_DATASOURCE_USERNAME (or press Enter to skip): "
set /p APP_PAYMENT_ENDPOINT="Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): "
set /p APP_INVENTORY_ENDPOINT="Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): "
set /p APP_NOTIFICATION_ENDPOINT="Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): "

rem The password is read without echo by PowerShell
set "DB_PASSWORD="
powershell -NoProfile -Command "$s = Read-Host 'Enter value for DB_PASSWORD (input hidden)' -AsSecureString; [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))" > "!TMP_SECRET!"
set /p DB_PASSWORD=<"!TMP_SECRET!"
del "!TMP_SECRET!" >nul 2>&1
if not defined DB_PASSWORD (
    echo DB_PASSWORD is required
    exit /b 1
)

echo Configuring kubectl for cluster !CLUSTER_NAME!
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (
    echo Could not configure kubectl, check the region, the cluster name and your IAM permissions
    exit /b 1
)

kubectl cluster-info || exit /b 1

echo Applying namespace
kubectl apply -f kubernetes\namespace.yaml
if !ERRORLEVEL! neq 0 goto :fail

echo Creating the Secret !APP_NAME!-secrets
kubectl create secret generic !APP_NAME!-secrets -n !NAMESPACE! --from-literal=DB_PASSWORD="!DB_PASSWORD!" --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 goto :fail

echo Applying the ConfigMap
kubectl apply -f kubernetes\configmap.yaml
if !ERRORLEVEL! neq 0 goto :fail

echo Filling in the placeholders of !DEPLOYMENT_FILE!
copy /y "!DEPLOYMENT_FILE!" "!DEPLOYMENT_BACKUP!" >nul
powershell -NoProfile -Command "$f = (Resolve-Path 'kubernetes\deployment.yaml').Path; $c = [IO.File]::ReadAllText($f); $d = [ordered]@{ IMAGE_URI = $env:IMAGE_URI; SPRING_DATASOURCE_URL = 'jdbc:sqlserver://db-prod.resorts-internal.com:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true'; SPRING_DATASOURCE_USERNAME = 'admin'; APP_PAYMENT_ENDPOINT = 'http://payment-svc.internal:9090/charge'; APP_INVENTORY_ENDPOINT = 'http://inventory-svc.internal:8081/rooms'; APP_NOTIFICATION_ENDPOINT = 'http://notify.internal:7070/send' }; foreach ($k in @($d.Keys)) { $v = [Environment]::GetEnvironmentVariable($k); if ([string]::IsNullOrEmpty($v)) { $v = $d[$k] }; $c = $c.Replace('{{' + $k + '}}', $v) }; [IO.File]::WriteAllText($f, $c)"
if !ERRORLEVEL! neq 0 goto :fail

echo Applying deployment, service and ingress
kubectl apply -f kubernetes\deployment.yaml
if !ERRORLEVEL! neq 0 goto :fail
kubectl apply -f kubernetes\service.yaml
if !ERRORLEVEL! neq 0 goto :fail
kubectl apply -f kubernetes\ingress.yaml
if !ERRORLEVEL! neq 0 goto :fail

echo Waiting for the rollout
kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE! --timeout=300s
if !ERRORLEVEL! neq 0 goto :fail

copy /y "!DEPLOYMENT_BACKUP!" "!DEPLOYMENT_FILE!" >nul
del "!DEPLOYMENT_BACKUP!" >nul 2>&1

kubectl get pods,svc,ingress -n !NAMESPACE!
echo.
echo The application URL is the address of the load balancer shown for the ingress above
echo Show it with kubectl get ingress !APP_NAME!-ingress -n !NAMESPACE! -o jsonpath={.status.loadBalancer.ingress[0].hostname}
echo Health endpoint /actuator/health
echo Rollback if needed with kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
endlocal
exit /b 0

:fail
if exist "!DEPLOYMENT_BACKUP!" (
    copy /y "!DEPLOYMENT_BACKUP!" "!DEPLOYMENT_FILE!" >nul
    del "!DEPLOYMENT_BACKUP!" >nul 2>&1
)
echo.
echo Deployment failed. To roll back
echo   kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
echo   kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE!
echo To inspect with kubectl describe pods -n !NAMESPACE! and kubectl logs deployment/!APP_NAME! -n !NAMESPACE!
exit /b 1
