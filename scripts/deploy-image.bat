@echo off & setlocal enabledelayedexpansion
rem Deploys the pushed image of Mono-Jav-Mqqsl-db-1 to Azure AKS with kubectl.
rem Run from the repository root: scripts\deploy-image.bat

set "APP_NAME=mono-jav-mqqsl-db-1"
set "NAMESPACE=mono-jav-mqqsl-db-1"
set "SECRET_NAME=!APP_NAME!-secrets"
set "DEPLOYMENT_FILE=kubernetes\deployment.yaml"
set "TEMPLATE_COPY=%TEMP%\!APP_NAME!-deployment-template.yaml"
set "WORK_FILE=%TEMP%\!APP_NAME!-deploy-work.txt"

where az >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo The Azure CLI az is required
    exit /b 1
)
where kubectl >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo kubectl is required
    exit /b 1
)

copy /y "!DEPLOYMENT_FILE!" "!TEMPLATE_COPY!" >nul

echo === Deploy !APP_NAME! to Azure AKS ===
set /p RESOURCE_GROUP="Enter the Azure resource group: "
set /p CLUSTER_NAME="Enter the AKS cluster name: "
set /p IMAGE_URI="Enter the image URI (registry/repository and tag): "

if "!RESOURCE_GROUP!"=="" goto :missing
if "!CLUSTER_NAME!"=="" goto :missing
if "!IMAGE_URI!"=="" goto :missing

set /p SPRING_DATASOURCE_URL="Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): "
set /p REDIS_HOST="Enter value for REDIS_HOST (or press Enter to skip): "
set /p PAYMENT_API_URL="Enter value for PAYMENT_API_URL (or press Enter to skip): "

set "PROMPT_TEXT=Enter value for DB_USERNAME (input is hidden, press Enter to skip)"
call :readsecret
set "DB_USERNAME=!SECRET_VALUE!"
set "PROMPT_TEXT=Enter value for DB_PASSWORD (input is hidden, press Enter to skip)"
call :readsecret
set "DB_PASSWORD=!SECRET_VALUE!"
set "PROMPT_TEXT=Enter value for REDIS_ACCESS_KEY (input is hidden, press Enter to skip)"
call :readsecret
set "REDIS_ACCESS_KEY=!SECRET_VALUE!"
set "SECRET_VALUE="

echo Configuring kubectl for the cluster
az aks get-credentials --resource-group !RESOURCE_GROUP! --name !CLUSTER_NAME! --overwrite-existing
if !ERRORLEVEL! neq 0 (
    echo az aks get-credentials failed. Check az login, the resource group and the cluster name
    goto :fail
)

kubectl cluster-info
if !ERRORLEVEL! neq 0 (
    echo kubectl cannot reach the cluster
    goto :fail
)

echo Applying the namespace
kubectl apply -f kubernetes\namespace.yaml
if !ERRORLEVEL! neq 0 (
    echo Applying namespace.yaml failed
    goto :fail
)

echo Creating the secret !SECRET_NAME!
kubectl create secret generic !SECRET_NAME! -n !NAMESPACE! "--from-literal=DB_USERNAME=!DB_USERNAME!" "--from-literal=DB_PASSWORD=!DB_PASSWORD!" "--from-literal=REDIS_ACCESS_KEY=!REDIS_ACCESS_KEY!" --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (
    echo Creating the secret failed
    goto :fail
)

echo Filling in the placeholders of deployment.yaml
call :replace IMAGE_URI "!IMAGE_URI!"
call :replace NAMESPACE "!NAMESPACE!"
call :replace SPRING_DATASOURCE_URL "!SPRING_DATASOURCE_URL!"
call :replace REDIS_HOST "!REDIS_HOST!"
call :replace PAYMENT_API_URL "!PAYMENT_API_URL!"

echo Applying deployment.yaml
kubectl apply -f kubernetes\deployment.yaml
if !ERRORLEVEL! neq 0 (
    echo Applying deployment.yaml failed
    goto :fail
)
echo Applying service.yaml
kubectl apply -f kubernetes\service.yaml
if !ERRORLEVEL! neq 0 (
    echo Applying service.yaml failed
    goto :fail
)
echo Applying ingress.yaml
kubectl apply -f kubernetes\ingress.yaml
if !ERRORLEVEL! neq 0 (
    echo Applying ingress.yaml failed
    goto :fail
)

echo Waiting for the rollout
kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE! --timeout=300s
if !ERRORLEVEL! neq 0 (
    echo The rollout did not finish
    goto :fail
)

kubectl get pods,svc,ingress -n !NAMESPACE!

set "INGRESS_HOST="
kubectl get ingress !APP_NAME!-ingress -n !NAMESPACE! -o "jsonpath={.spec.rules[0].host}" > "!WORK_FILE!" 2>nul
set /p INGRESS_HOST=<"!WORK_FILE!"
del "!WORK_FILE!" >nul 2>&1
echo.
echo Application host is !INGRESS_HOST!
echo Open it with the http scheme, the health check is at /actuator/health
echo Point the DNS record of the host to the ingress address shown above
echo Rollback if needed with kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!

call :restore
endlocal
exit /b 0

:missing
echo The resource group, the cluster name and the image URI are required
call :restore
exit /b 1

:fail
echo.
echo Deployment failed. To roll back
echo   kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
echo   kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE!
echo To inspect the failure
echo   kubectl describe pods -n !NAMESPACE!
echo   kubectl logs deployment/!APP_NAME! -n !NAMESPACE!
call :restore
exit /b 1

:restore
if exist "!TEMPLATE_COPY!" (
    copy /y "!TEMPLATE_COPY!" "!DEPLOYMENT_FILE!" >nul
    del "!TEMPLATE_COPY!" >nul 2>&1
)
exit /b 0

:readsecret
rem Reads a value without echo through PowerShell and a temporary file
set "SECRET_VALUE="
if exist "!WORK_FILE!" del "!WORK_FILE!"
powershell -NoProfile -Command "$s = Read-Host -AsSecureString ([Environment]::GetEnvironmentVariable('PROMPT_TEXT')); $p = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)); Set-Content -NoNewline -Path ([Environment]::GetEnvironmentVariable('WORK_FILE')) -Value $p"
if exist "!WORK_FILE!" (
    set /p SECRET_VALUE=<"!WORK_FILE!"
    del "!WORK_FILE!" >nul 2>&1
)
exit /b 0

:replace
rem Usage call :replace PLACEHOLDER_NAME value
set "PH_NAME=%~1"
set "PH_VALUE=%~2"
powershell -NoProfile -Command "$f = 'kubernetes/deployment.yaml'; $path = Join-Path ([Environment]::CurrentDirectory) $f; $t = [IO.File]::ReadAllText($path); $t = $t.Replace('{{' + [Environment]::GetEnvironmentVariable('PH_NAME') + '}}', [Environment]::GetEnvironmentVariable('PH_VALUE')); [IO.File]::WriteAllText($path, $t, (New-Object Text.UTF8Encoding($false)))"
if !ERRORLEVEL! neq 0 (
    echo Could not fill in the placeholder !PH_NAME!
    exit /b 1
)
exit /b 0
