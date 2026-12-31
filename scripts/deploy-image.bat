@echo off & setlocal enabledelayedexpansion
rem Deploys the pushed resortslite image to Azure AKS with kubectl.
rem Run from the repository root with scripts\deploy-image.bat

set APP_NAME=resortslite
set NAMESPACE=resortslite

echo === Deploy !APP_NAME! to Azure AKS ===

where az >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo ERROR the Azure CLI az is not installed or not in PATH
    exit /b 1
)
where kubectl >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo ERROR kubectl is not installed or not in PATH
    exit /b 1
)

set /p RESOURCE_GROUP="Enter the Azure resource group: "
set /p CLUSTER_NAME="Enter the AKS cluster name: "
set /p IMAGE_URI="Enter the image URI (registry/repository and tag): "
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

set /p DB_HOST="Enter value for DB_HOST (or press Enter to skip): "
set /p DB_PORT="Enter value for DB_PORT (or press Enter to skip, default 1433): "
set /p DB_NAME="Enter value for DB_NAME (or press Enter to skip, default ResortsDB): "
set /p REDIS_HOST="Enter value for REDIS_HOST (or press Enter to skip): "
set /p REDIS_PORT="Enter value for REDIS_PORT (or press Enter to skip, default 6380): "
set /p REDIS_SSL="Enter value for REDIS_SSL (or press Enter to skip, default true): "
set /p PAYMENT_API_URL="Enter value for PAYMENT_API_URL (or press Enter to skip): "
if "!DB_PORT!"=="" set DB_PORT=1433
if "!DB_NAME!"=="" set DB_NAME=ResortsDB
if "!REDIS_PORT!"=="" set REDIS_PORT=6380
if "!REDIS_SSL!"=="" set REDIS_SSL=true

echo The next values are credentials stored in the Kubernetes Secret !APP_NAME!-secrets
echo Note that cmd cannot hide the typing, use scripts/deploy-image.sh where you can
set /p DB_USERNAME="Enter value for DB_USERNAME: "
set /p DB_PASSWORD="Enter value for DB_PASSWORD: "
set /p REDIS_PASSWORD="Enter value for REDIS_PASSWORD: "

echo Configuring kubectl for the AKS cluster...
az aks get-credentials --resource-group !RESOURCE_GROUP! --name !CLUSTER_NAME! --overwrite-existing
if !ERRORLEVEL! neq 0 (
    echo ERROR az aks get-credentials failed. Check the resource group, the cluster name and az login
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
    echo ERROR namespace apply failed
    exit /b 1
)

echo Creating the Secret !APP_NAME!-secrets...
kubectl create secret generic !APP_NAME!-secrets -n !NAMESPACE! --from-literal=DB_USERNAME=!DB_USERNAME! --from-literal=DB_PASSWORD=!DB_PASSWORD! --from-literal=REDIS_PASSWORD=!REDIS_PASSWORD! --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (
    echo ERROR secret creation failed
    exit /b 1
)

echo Replacing the placeholders in a copy of kubernetes\deployment.yaml...
set RENDERED=resortslite-deployment.rendered.yaml
powershell -NoProfile -Command "$t = Get-Content -Raw 'kubernetes\deployment.yaml'; $pay = $env:PAYMENT_API_URL; if (-not $pay) { $pay = 'http://payment-svc.internal:9090/payments/charge' }; $t = $t.Replace('{{IMAGE_URI}}', $env:IMAGE_URI).Replace('{{NAMESPACE}}', $env:NAMESPACE).Replace('{{DB_HOST}}', $env:DB_HOST).Replace('{{DB_PORT}}', $env:DB_PORT).Replace('{{DB_NAME}}', $env:DB_NAME).Replace('{{REDIS_HOST}}', $env:REDIS_HOST).Replace('{{REDIS_PORT}}', $env:REDIS_PORT).Replace('{{REDIS_SSL}}', $env:REDIS_SSL).Replace('{{PAYMENT_API_URL}}', $pay); Set-Content -Path $env:RENDERED -Value $t"
if !ERRORLEVEL! neq 0 (
    echo ERROR placeholder replacement failed
    exit /b 1
)

echo Applying the manifests...
kubectl apply -f !RENDERED!
if !ERRORLEVEL! neq 0 (
    echo ERROR deployment apply failed
    del "!RENDERED!"
    exit /b 1
)
del "!RENDERED!"
kubectl apply -f kubernetes\service.yaml
if !ERRORLEVEL! neq 0 (
    echo ERROR service apply failed
    exit /b 1
)
kubectl apply -f kubernetes\ingress.yaml
if !ERRORLEVEL! neq 0 (
    echo ERROR ingress apply failed
    exit /b 1
)

echo Waiting for the rollout...
kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE! --timeout=300s
if !ERRORLEVEL! neq 0 (
    echo ERROR the rollout did not finish
    echo Rollback with kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
    echo Inspect with kubectl describe pods -n !NAMESPACE!
    exit /b 1
)

kubectl get pods,svc,ingress -n !NAMESPACE!

set INGRESS_ADDRESS=
kubectl get ingress !APP_NAME!-ingress -n !NAMESPACE! -o jsonpath="{.status.loadBalancer.ingress[0].ip}" > "%TEMP%\resortslite-ingress.txt" 2>nul
set /p INGRESS_ADDRESS=<"%TEMP%\resortslite-ingress.txt"
del "%TEMP%\resortslite-ingress.txt"
if not "!INGRESS_ADDRESS!"=="" (
    echo Application address is !INGRESS_ADDRESS! with host header !APP_NAME!.example.com
) else (
    echo The ingress has no address yet. Check again with kubectl get ingress -n !NAMESPACE!
)
echo Rollback if needed with kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
endlocal
