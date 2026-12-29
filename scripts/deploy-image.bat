@echo off & setlocal enabledelayedexpansion

rem Deploys the pushed ResortsLite image to Azure AKS with kubectl.
rem Run from the repository root with scripts\deploy-image.bat

set "APP_NAME=resortslite"
set "NAMESPACE=resortslite"
set "MANIFEST=kubernetes\deployment.yaml"
set "BACKUP_FILE=%TEMP%\resortslite-deployment-template.yaml"
set "TMP_OUT=%TEMP%\resortslite-deploy-image.txt"

echo === Deploy !APP_NAME! to Azure AKS ===

where az >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo ERROR the Azure CLI is not installed or not in PATH
    exit /b 1
)
where kubectl >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo ERROR kubectl is not installed or not in PATH
    exit /b 1
)

set /p RESOURCE_GROUP="Enter the Azure resource group: "
set /p CLUSTER_NAME="Enter the AKS cluster name: "
set /p IMAGE_URI="Enter the image URI, registry/repository and tag: "

if "!RESOURCE_GROUP!"=="" (
    echo ERROR the resource group is required
    exit /b 1
)
if "!CLUSTER_NAME!"=="" (
    echo ERROR the cluster name is required
    exit /b 1
)
if "!IMAGE_URI!"=="" (
    echo ERROR the image URI is required
    exit /b 1
)

echo.
echo Application settings
set /p SPRING_PROFILES_ACTIVE="Enter value for SPRING_PROFILES_ACTIVE (or press Enter to skip): "
set /p DB_HOST="Enter value for DB_HOST (or press Enter to skip): "
set /p DB_PORT="Enter value for DB_PORT (or press Enter to skip): "
set /p DB_NAME="Enter value for DB_NAME (or press Enter to skip): "
set /p REDIS_HOST="Enter value for REDIS_HOST (or press Enter to skip): "
set /p REDIS_PORT="Enter value for REDIS_PORT (or press Enter to skip): "
set /p REDIS_SSL="Enter value for REDIS_SSL (or press Enter to skip): "
set /p PAYMENT_API_URL="Enter value for PAYMENT_API_URL (or press Enter to skip): "
set /p PAYMENT_ENDPOINT="Enter value for PAYMENT_ENDPOINT (or press Enter to skip): "
set /p INVENTORY_ENDPOINT="Enter value for INVENTORY_ENDPOINT (or press Enter to skip): "
set /p NOTIFICATION_ENDPOINT="Enter value for NOTIFICATION_ENDPOINT (or press Enter to skip): "

if "!DB_HOST!"=="" (
    echo ERROR DB_HOST is required by the application
    exit /b 1
)
if "!REDIS_HOST!"=="" (
    echo ERROR REDIS_HOST is required by the application
    exit /b 1
)

echo.
echo Credentials, the passwords are not shown
set /p DB_USERNAME="Enter value for DB_USERNAME (or press Enter to skip): "
set "SECRET_LABEL=Enter value for DB_PASSWORD (or press Enter to skip)"
powershell -NoProfile -Command "$s = Read-Host $env:SECRET_LABEL -AsSecureString; $p = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)); [System.IO.File]::WriteAllText($env:TMP_OUT, $p)"
set /p DB_PASSWORD=<"!TMP_OUT!"
del "!TMP_OUT!" >nul 2>&1
set "SECRET_LABEL=Enter value for REDIS_PASSWORD (or press Enter to skip)"
powershell -NoProfile -Command "$s = Read-Host $env:SECRET_LABEL -AsSecureString; $p = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)); [System.IO.File]::WriteAllText($env:TMP_OUT, $p)"
set /p REDIS_PASSWORD=<"!TMP_OUT!"
del "!TMP_OUT!" >nul 2>&1

if "!DB_USERNAME!"=="" (
    echo ERROR DB_USERNAME is required, none can stay empty
    exit /b 1
)
if "!DB_PASSWORD!"=="" (
    echo ERROR DB_PASSWORD is required, none can stay empty
    exit /b 1
)
if "!REDIS_PASSWORD!"=="" (
    echo ERROR REDIS_PASSWORD is required, none can stay empty
    exit /b 1
)

echo Configuring kubectl for the cluster...
az aks get-credentials --resource-group !RESOURCE_GROUP! --name !CLUSTER_NAME! --overwrite-existing
if !ERRORLEVEL! neq 0 (
    echo ERROR az aks get-credentials failed, run az login and check the resource group and the cluster name
    exit /b 1
)

kubectl cluster-info
if !ERRORLEVEL! neq 0 (
    echo ERROR kubectl cannot reach the cluster
    exit /b 1
)

echo Applying the namespace...
kubectl apply -f kubernetes\namespace.yaml
if !ERRORLEVEL! neq 0 (
    echo ERROR could not apply namespace.yaml
    exit /b 1
)

echo Creating the Secret !APP_NAME!-secrets...
kubectl create secret generic !APP_NAME!-secrets -n !NAMESPACE! "--from-literal=DB_USERNAME=!DB_USERNAME!" "--from-literal=DB_PASSWORD=!DB_PASSWORD!" "--from-literal=REDIS_PASSWORD=!REDIS_PASSWORD!" --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (
    echo ERROR could not create the Secret
    exit /b 1
)

echo Filling in the placeholders...
copy /y "!MANIFEST!" "!BACKUP_FILE!" >nul
call :replace_placeholder IMAGE_URI ""
call :replace_placeholder NAMESPACE ""
call :replace_placeholder SPRING_PROFILES_ACTIVE "prod"
call :replace_placeholder DB_HOST ""
call :replace_placeholder DB_PORT "1433"
call :replace_placeholder DB_NAME "ResortsDB"
call :replace_placeholder REDIS_HOST ""
call :replace_placeholder REDIS_PORT "6380"
call :replace_placeholder REDIS_SSL "true"
call :replace_placeholder PAYMENT_API_URL "http://payment-svc:9090/payments/charge"
call :replace_placeholder PAYMENT_ENDPOINT "http://payment-svc.internal:9090/charge"
call :replace_placeholder INVENTORY_ENDPOINT "http://inventory-svc.internal:8081/rooms"
call :replace_placeholder NOTIFICATION_ENDPOINT "http://notify.internal:7070/send"

echo Applying the manifests...
kubectl apply -f kubernetes\deployment.yaml
if !ERRORLEVEL! neq 0 (
    echo ERROR could not apply deployment.yaml
    call :restore_template
    goto :rollback_help
)
kubectl apply -f kubernetes\service.yaml
if !ERRORLEVEL! neq 0 (
    echo ERROR could not apply service.yaml
    call :restore_template
    goto :rollback_help
)
kubectl apply -f kubernetes\ingress.yaml
if !ERRORLEVEL! neq 0 (
    echo ERROR could not apply ingress.yaml
    call :restore_template
    goto :rollback_help
)
call :restore_template

echo Waiting for the rollout...
kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE! --timeout=300s
if !ERRORLEVEL! neq 0 (
    echo ERROR the rollout did not finish
    goto :rollback_help
)

echo.
kubectl get pods,svc,ingress -n !NAMESPACE!

set "APP_IP="
kubectl get ingress !APP_NAME!-ingress -n !NAMESPACE! -o jsonpath="{.status.loadBalancer.ingress[0].ip}" > "!TMP_OUT!" 2>nul
set /p APP_IP=<"!TMP_OUT!"
del "!TMP_OUT!" >nul 2>&1
echo.
if not "!APP_IP!"=="" (
    echo Application address is !APP_IP! with the host !APP_NAME!.example.com in the Host header or in DNS
) else (
    echo The ingress has no address yet, check again with kubectl get ingress -n !NAMESPACE!
)

echo.
echo To roll back later, run kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
echo === Deployment finished ===
endlocal
exit /b 0

:replace_placeholder
rem usage, call :replace_placeholder NAME "default used when the value is empty"
set "PH_NAME=%~1"
set "PH_DEFAULT=%~2"
powershell -NoProfile -Command "$v = [Environment]::GetEnvironmentVariable($env:PH_NAME); if ([string]::IsNullOrEmpty($v)) { $v = $env:PH_DEFAULT }; $f = (Resolve-Path $env:MANIFEST).Path; $t = [System.IO.File]::ReadAllText($f); $t = $t.Replace('{{' + $env:PH_NAME + '}}', $v); [System.IO.File]::WriteAllText($f, $t, (New-Object System.Text.UTF8Encoding($false)))"
if !ERRORLEVEL! neq 0 (
    echo ERROR could not fill in the placeholder !PH_NAME!
    call :restore_template
    exit /b 1
)
exit /b 0

:restore_template
if exist "!BACKUP_FILE!" (
    copy /y "!BACKUP_FILE!" "!MANIFEST!" >nul
    del "!BACKUP_FILE!" >nul 2>&1
)
exit /b 0

:rollback_help
echo.
echo The deployment failed. To roll back
echo   kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
echo   kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE!
echo To inspect
echo   kubectl describe pods -n !NAMESPACE!
echo   kubectl logs deployment/!APP_NAME! -n !NAMESPACE!
exit /b 1
