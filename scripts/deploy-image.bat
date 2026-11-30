@echo off
setlocal enabledelayedexpansion
rem Deploys the pushed image to GKE with kubectl.
rem Run from the repository root with scripts\deploy-image.bat

set APP_NAME=mono-jav-mqqsl-db-e1
set NAMESPACE=mono-jav-mqqsl-db-e1
set DEPLOYMENT_FILE=kubernetes\deployment.yaml
set "TMP_FILE=%TEMP%\deploy-image-%RANDOM%.txt"
set "TEMPLATE_COPY=%TEMP%\deployment-template-%RANDOM%.yaml"

powershell -NoProfile -Command "[string][char]58" > "!TMP_FILE!"
set /p COLON=<"!TMP_FILE!"

echo === Deployment of !APP_NAME! to GCP GKE ===

where gcloud >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo ERROR gcloud is not installed or not in the PATH
    exit /b 1
)
where kubectl >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo ERROR kubectl is not installed or not in the PATH
    exit /b 1
)

set /p GCP_PROJECT="Enter the GCP project ID "
set /p GCP_ZONE="Enter the GKE cluster zone (for example us-central1-a) "
set /p CLUSTER_NAME="Enter the GKE cluster name "
set /p IMAGE_URI="Enter the image URI (registry path with tag) "
if "!GCP_PROJECT!"=="" (echo ERROR project ID is required & exit /b 1)
if "!GCP_ZONE!"=="" (echo ERROR zone is required & exit /b 1)
if "!CLUSTER_NAME!"=="" (echo ERROR cluster name is required & exit /b 1)
if "!IMAGE_URI!"=="" (echo ERROR image URI is required & exit /b 1)

set /p REDIS_HOST="Enter value for REDIS_HOST (or press Enter to skip) "
set /p REDIS_PORT="Enter value for REDIS_PORT (or press Enter to skip) "
set /p PAYMENT_API_URL="Enter value for PAYMENT_API_URL (or press Enter to skip) "
echo Enter value for REDIS_PASSWORD, the Redis AUTH string (or press Enter to skip), input is hidden
powershell -NoProfile -Command "$s = Read-Host -AsSecureString; [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))" > "!TMP_FILE!"
set "REDIS_PASSWORD="
set /p REDIS_PASSWORD=<"!TMP_FILE!"
del "!TMP_FILE!" >nul 2>&1

rem Defaults for skipped values, the same as the application's own
if "!REDIS_HOST!"=="" set REDIS_HOST=localhost
if "!REDIS_PORT!"=="" set REDIS_PORT=6379
if "!PAYMENT_API_URL!"=="" set PAYMENT_API_URL=http!COLON!//payment-svc!COLON!9090/payments/charge

echo Configuring kubectl for the cluster
call gcloud container clusters get-credentials !CLUSTER_NAME! --zone !GCP_ZONE! --project !GCP_PROJECT!
if !ERRORLEVEL! neq 0 (
    echo ERROR could not get the credentials of cluster !CLUSTER_NAME!
    exit /b 1
)
kubectl cluster-info
if !ERRORLEVEL! neq 0 (
    echo ERROR kubectl cannot reach the cluster
    exit /b 1
)

echo Applying the namespace
kubectl apply -f kubernetes\namespace.yaml
if !ERRORLEVEL! neq 0 (
    echo ERROR namespace apply failed
    goto :failed
)

echo Creating the secret !APP_NAME!-secrets
kubectl create secret generic !APP_NAME!-secrets -n !NAMESPACE! --from-literal=redis-password="!REDIS_PASSWORD!" --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (
    echo ERROR secret creation failed
    goto :failed
)

echo Replacing the placeholders in !DEPLOYMENT_FILE!
copy /y "!DEPLOYMENT_FILE!" "!TEMPLATE_COPY!" >nul
powershell -NoProfile -Command "(Get-Content -Raw 'kubernetes\deployment.yaml').Replace('{{IMAGE_URI}}',$env:IMAGE_URI).Replace('{{REDIS_HOST}}',$env:REDIS_HOST).Replace('{{REDIS_PORT}}',$env:REDIS_PORT).Replace('{{PAYMENT_API_URL}}',$env:PAYMENT_API_URL) | Set-Content -NoNewline 'kubernetes\deployment.yaml'"
if !ERRORLEVEL! neq 0 (
    echo ERROR placeholder replacement failed
    goto :failed
)

echo Applying the deployment, service and ingress
kubectl apply -f !DEPLOYMENT_FILE!
if !ERRORLEVEL! neq 0 (
    echo ERROR deployment apply failed
    goto :failed
)
kubectl apply -f kubernetes\service.yaml
if !ERRORLEVEL! neq 0 (
    echo ERROR service apply failed
    goto :failed
)
kubectl apply -f kubernetes\ingress.yaml
if !ERRORLEVEL! neq 0 (
    echo ERROR ingress apply failed
    goto :failed
)

echo Waiting for the rollout
kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE! --timeout=300s
if !ERRORLEVEL! neq 0 (
    echo ERROR rollout did not finish
    goto :failed
)

kubectl get pods,svc,ingress -n !NAMESPACE!

set "INGRESS_IP="
kubectl get ingress !APP_NAME!-ingress -n !NAMESPACE! -o "jsonpath={.status.loadBalancer.ingress[0].ip}" > "!TMP_FILE!" 2>nul
set /p INGRESS_IP=<"!TMP_FILE!"
del "!TMP_FILE!" >nul 2>&1
if not "!INGRESS_IP!"=="" (
    echo Application address is !INGRESS_IP! with the Host header !APP_NAME!.example.com
) else (
    echo The ingress has no address yet, GKE takes a few minutes. Check with kubectl get ingress -n !NAMESPACE!
)

call :restore
echo To roll back later, run kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
endlocal
exit /b 0

:failed
call :restore
echo Deployment failed. To roll back, run kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
echo To inspect, run kubectl describe pods -n !NAMESPACE!
endlocal
exit /b 1

:restore
if exist "!TEMPLATE_COPY!" (
    copy /y "!TEMPLATE_COPY!" "!DEPLOYMENT_FILE!" >nul
    del "!TEMPLATE_COPY!" >nul 2>&1
)
exit /b 0
