@echo off & setlocal enabledelayedexpansion
rem Deploys the pushed resortslite image to Azure AKS with kubectl.
rem Run from the repository root: scripts\deploy-image.bat

set "APP_NAME=resortslite"
set "NAMESPACE=resortslite"

where az >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo Azure CLI - az - is required
    exit /b 1
)
where kubectl >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo kubectl is required
    exit /b 1
)

echo === Deploy !APP_NAME! to Azure AKS ===
set /p RESOURCE_GROUP="Enter the Azure resource group: "
set /p CLUSTER_NAME="Enter the AKS cluster name: "
set /p IMAGE_URI="Enter the image URI - registry/path and tag: "

if "!RESOURCE_GROUP!"=="" (
    echo Resource group is required
    exit /b 1
)
if "!CLUSTER_NAME!"=="" (
    echo Cluster name is required
    exit /b 1
)
if "!IMAGE_URI!"=="" (
    echo Image URI is required
    exit /b 1
)

set /p SPRING_DATASOURCE_URL="Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): "
set /p SPRING_DATASOURCE_USERNAME="Enter value for SPRING_DATASOURCE_USERNAME (or press Enter to skip): "
set /p APP_PAYMENT_ENDPOINT="Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): "
set /p APP_INVENTORY_ENDPOINT="Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): "
set /p APP_NOTIFICATION_ENDPOINT="Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): "

rem The password is read without echo by PowerShell and passed through a temp file
powershell -NoProfile -Command "$s=Read-Host 'Enter value for DB_PASSWORD' -AsSecureString; $b=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($s); $p=[Runtime.InteropServices.Marshal]::PtrToStringAuto($b); Set-Content -Path $env:TEMP\resortslite-pw.txt -Value $p -NoNewline"
if !ERRORLEVEL! neq 0 (
    echo Reading the password failed
    exit /b 1
)
set "DB_PASSWORD="
set /p DB_PASSWORD=<"%TEMP%\resortslite-pw.txt"
del "%TEMP%\resortslite-pw.txt"
if "!DB_PASSWORD!"=="" (
    echo DB_PASSWORD is required
    exit /b 1
)

echo Configuring kubectl for the AKS cluster...
az aks get-credentials --resource-group !RESOURCE_GROUP! --name !CLUSTER_NAME! --overwrite-existing
if !ERRORLEVEL! neq 0 (
    echo az aks get-credentials failed
    exit /b 1
)
kubectl cluster-info
if !ERRORLEVEL! neq 0 (
    echo kubectl cannot reach the cluster
    exit /b 1
)

echo Filling the placeholders in kubernetes\deployment.yaml...
copy /y kubernetes\deployment.yaml kubernetes\deployment.yaml.orig >nul
powershell -NoProfile -Command "$f='kubernetes\deployment.yaml'; $t=Get-Content -Raw $f; $d=@{SPRING_DATASOURCE_URL='jdbc:sqlserver://db-prod.resorts-internal.com:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true'; SPRING_DATASOURCE_USERNAME='admin'; APP_PAYMENT_ENDPOINT='http://payment-svc.internal:9090/charge'; APP_INVENTORY_ENDPOINT='http://inventory-svc.internal:8081/rooms'; APP_NOTIFICATION_ENDPOINT='http://notify.internal:7070/send'}; foreach($k in $d.Keys){ $v=[Environment]::GetEnvironmentVariable($k); if([string]::IsNullOrEmpty($v)){$v=$d[$k]}; $t=$t.Replace('{{'+$k+'}}',$v) }; $t=$t.Replace('{{IMAGE_URI}}',$env:IMAGE_URI).Replace('{{NAMESPACE}}',$env:NAMESPACE); Set-Content -Path $f -Value $t -NoNewline"
if !ERRORLEVEL! neq 0 (
    echo Filling the placeholders failed
    move /y kubernetes\deployment.yaml.orig kubernetes\deployment.yaml >nul
    exit /b 1
)

echo Applying the namespace...
kubectl apply -f kubernetes\namespace.yaml
if !ERRORLEVEL! neq 0 (
    echo Applying namespace.yaml failed
    move /y kubernetes\deployment.yaml.orig kubernetes\deployment.yaml >nul
    exit /b 1
)

echo Creating the Secret !APP_NAME!-secrets...
kubectl create secret generic !APP_NAME!-secrets -n !NAMESPACE! --from-literal=DB_PASSWORD="!DB_PASSWORD!" --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (
    echo Creating the Secret failed
    move /y kubernetes\deployment.yaml.orig kubernetes\deployment.yaml >nul
    exit /b 1
)

echo Applying the deployment, service and ingress...
kubectl apply -f kubernetes\deployment.yaml
set "DEPLOY_RESULT=!ERRORLEVEL!"
move /y kubernetes\deployment.yaml.orig kubernetes\deployment.yaml >nul
if !DEPLOY_RESULT! neq 0 (
    echo Applying deployment.yaml failed
    exit /b 1
)
kubectl apply -f kubernetes\service.yaml
if !ERRORLEVEL! neq 0 (
    echo Applying service.yaml failed
    exit /b 1
)
kubectl apply -f kubernetes\ingress.yaml
if !ERRORLEVEL! neq 0 (
    echo Applying ingress.yaml failed
    exit /b 1
)

echo Waiting for the rollout...
kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE! --timeout=300s
if !ERRORLEVEL! neq 0 (
    echo Rollout failed. To go back to the previous version run
    echo   kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
    echo To investigate run
    echo   kubectl describe pods -n !NAMESPACE! -l app=!APP_NAME!
    echo   kubectl logs -n !NAMESPACE! -l app=!APP_NAME! --tail=100
    exit /b 1
)

kubectl get pods,svc,ingress -n !NAMESPACE!
echo The application URL is http://!APP_NAME!.example.com/ - the ingress address is in the list above
echo Deployment finished.
endlocal
