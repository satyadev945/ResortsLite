@echo off & setlocal enabledelayedexpansion
rem Deploy the pushed image to AWS EKS. Run from the repository root with scripts\deploy-image.bat

set "APP_NAME=m-mono-jv-mqs-2"
set "NAMESPACE=m-mono-jv-mqs-2"
set "SECRET_NAME=m-mono-jv-mqs-2-secrets"

where aws >nul 2>&1
if !ERRORLEVEL! neq 0 (echo The AWS CLI is not installed or not in PATH & exit /b 1)
where kubectl >nul 2>&1
if !ERRORLEVEL! neq 0 (echo kubectl is not installed or not in PATH & exit /b 1)
where powershell >nul 2>&1
if !ERRORLEVEL! neq 0 (echo PowerShell is required & exit /b 1)

set /p AWS_REGION="Enter AWS region, for example us-east-1: "
set /p CLUSTER_NAME="Enter EKS cluster name: "
set /p IMAGE_URI="Enter the image URI, the full path with registry and tag: "
if "!AWS_REGION!"=="" (echo Region is required & exit /b 1)
if "!CLUSTER_NAME!"=="" (echo Cluster name is required & exit /b 1)
if "!IMAGE_URI!"=="" (echo Image URI is required & exit /b 1)

echo Application settings, press Enter to keep the application default
set /p SPRING_PROFILES_ACTIVE="Enter value for SPRING_PROFILES_ACTIVE (or press Enter to skip): "
set /p SPRING_DATASOURCE_URL="Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): "
set /p SPRING_DATASOURCE_USERNAME="Enter value for SPRING_DATASOURCE_USERNAME (or press Enter to skip): "
set /p APP_PAYMENT_ENDPOINT="Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): "
set /p APP_INVENTORY_ENDPOINT="Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): "
set /p APP_NOTIFICATION_ENDPOINT="Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): "

rem The password is read hidden by PowerShell and kept only in a temporary file
set "PW_FILE=%TEMP%\!APP_NAME!-db-password.txt"
powershell -NoProfile -Command "$p = Read-Host -AsSecureString 'Enter value for DB_PASSWORD'; [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($p)) | Set-Content -NoNewline -Path $env:PW_FILE"
if !ERRORLEVEL! neq 0 (echo Could not read DB_PASSWORD & exit /b 1)

echo Configuring kubectl
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (echo Could not configure kubectl, check the AWS credentials, region and cluster name & del "!PW_FILE!" >nul 2>&1 & exit /b 1)
kubectl cluster-info
if !ERRORLEVEL! neq 0 (echo Cannot reach the cluster & del "!PW_FILE!" >nul 2>&1 & exit /b 1)

echo Applying the namespace
kubectl apply -f kubernetes\namespace.yaml
if !ERRORLEVEL! neq 0 (echo Namespace apply failed & del "!PW_FILE!" >nul 2>&1 & exit /b 1)

echo Creating the Secret !SECRET_NAME!
kubectl create secret generic !SECRET_NAME! -n !NAMESPACE! --from-file=DB_PASSWORD="!PW_FILE!" --dry-run=client -o yaml | kubectl apply -f -
set "SECRET_RC=!ERRORLEVEL!"
del "!PW_FILE!" >nul 2>&1
if !SECRET_RC! neq 0 (echo Secret creation failed & exit /b 1)

echo Filling in the placeholders, the template stays unchanged
set "RENDERED=%TEMP%\!APP_NAME!-deployment.yaml"
powershell -NoProfile -Command "$c = Get-Content -Raw -Path 'kubernetes\deployment.yaml'; $d = @{ SPRING_PROFILES_ACTIVE='prod'; SPRING_DATASOURCE_URL='jdbc:sqlserver://db-prod.resorts-internal.com:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true'; SPRING_DATASOURCE_USERNAME='admin'; APP_PAYMENT_ENDPOINT='http://payment-svc.internal:9090/charge'; APP_INVENTORY_ENDPOINT='http://inventory-svc.internal:8081/rooms'; APP_NOTIFICATION_ENDPOINT='http://notify.internal:7070/send' }; foreach ($n in @('IMAGE_URI','NAMESPACE','SPRING_PROFILES_ACTIVE','SPRING_DATASOURCE_URL','SPRING_DATASOURCE_USERNAME','APP_PAYMENT_ENDPOINT','APP_INVENTORY_ENDPOINT','APP_NOTIFICATION_ENDPOINT')) { $v = [Environment]::GetEnvironmentVariable($n); if ([string]::IsNullOrEmpty($v) -and $d.ContainsKey($n)) { $v = $d[$n] }; $c = $c.Replace('{{' + $n + '}}', $v) }; Set-Content -NoNewline -Path $env:RENDERED -Value $c"
if !ERRORLEVEL! neq 0 (echo Could not fill in the placeholders & exit /b 1)

echo Applying deployment, service and ingress
kubectl apply -f "!RENDERED!"
if !ERRORLEVEL! neq 0 (echo Deployment apply failed & del "!RENDERED!" >nul 2>&1 & exit /b 1)
del "!RENDERED!" >nul 2>&1
kubectl apply -f kubernetes\service.yaml
if !ERRORLEVEL! neq 0 (echo Service apply failed & exit /b 1)
kubectl apply -f kubernetes\ingress.yaml
if !ERRORLEVEL! neq 0 (echo Ingress apply failed, is the AWS Load Balancer Controller installed & exit /b 1)

echo Waiting for the rollout
kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE! --timeout=300s
if !ERRORLEVEL! neq 0 (
    echo The rollout did not complete
    echo Inspect with kubectl describe pods -n !NAMESPACE! and kubectl logs deployment/!APP_NAME! -n !NAMESPACE!
    echo Roll back with kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
    exit /b 1
)

kubectl get pods,svc,ingress -n !NAMESPACE!

set "HOST_FILE=%TEMP%\!APP_NAME!-ingress-host.txt"
kubectl get ingress !APP_NAME!-ingress -n !NAMESPACE! -o jsonpath="{.status.loadBalancer.ingress[0].hostname}" > "!HOST_FILE!" 2>nul
set "INGRESS_HOST="
set /p INGRESS_HOST=<"!HOST_FILE!"
del "!HOST_FILE!" >nul 2>&1
if not "!INGRESS_HOST!"=="" (
    echo The application is served by the load balancer !INGRESS_HOST! and its health path is /actuator/health
) else (
    echo The load balancer address is not assigned yet, check with kubectl get ingress -n !NAMESPACE!
)

echo To roll back this release run kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
endlocal
