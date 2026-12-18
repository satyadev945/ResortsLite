@echo off
setlocal enabledelayedexpansion

echo Deploy image to AWS EKS - resortslite

set "PROJECT_NAME=resortslite"
set "NAMESPACE=resortslite"

set /p AWS_REGION="Enter AWS region (default us-east-1): "
if "!AWS_REGION!"=="" set "AWS_REGION=us-east-1"

set /p CLUSTER_NAME="Enter EKS cluster name: "
if "!CLUSTER_NAME!"=="" (
    echo EKS cluster name is required
    exit /b 1
)

set /p IMAGE_URI="Enter image URI (full path with registry and tag): "
if "!IMAGE_URI!"=="" (
    echo Image URI is required
    exit /b 1
)

echo.
echo Enter the values for the application environment (press Enter to keep the current value)

set /p SPRING_DATASOURCE_URL="Enter value for SPRING_DATASOURCE_URL: "
if "!SPRING_DATASOURCE_URL!"=="" set "SPRING_DATASOURCE_URL=jdbc:oracle:thin:@db-prod.resorts-internal.com:1521:ORCL"

set /p APP_PAYMENT_ENDPOINT="Enter value for APP_PAYMENT_ENDPOINT: "
if "!APP_PAYMENT_ENDPOINT!"=="" set "APP_PAYMENT_ENDPOINT=http://payment-svc.internal:9090/charge"

set /p APP_INVENTORY_ENDPOINT="Enter value for APP_INVENTORY_ENDPOINT: "
if "!APP_INVENTORY_ENDPOINT!"=="" set "APP_INVENTORY_ENDPOINT=http://inventory-svc.internal:8081/rooms"

set /p APP_NOTIFICATION_ENDPOINT="Enter value for APP_NOTIFICATION_ENDPOINT: "
if "!APP_NOTIFICATION_ENDPOINT!"=="" set "APP_NOTIFICATION_ENDPOINT=http://notify.internal:7070/send"

set /p DB_PASSWORD="Enter value for DB_PASSWORD: "
if "!DB_PASSWORD!"=="" (
    echo DB_PASSWORD is required
    exit /b 1
)

echo Configuring kubectl for the EKS cluster

aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (
    echo Failed to configure kubectl for the EKS cluster
    exit /b 1
)

kubectl cluster-info
if !ERRORLEVEL! neq 0 (
    echo kubectl cluster check failed
    exit /b 1
)

echo Replacing placeholders in the manifests

powershell -NoProfile -Command "$f='kubernetes/deployment.yaml'; $c=Get-Content -Path $f -Raw; $c=$c.Replace('{{IMAGE_URI}}', $env:IMAGE_URI).Replace('{{NAMESPACE}}', $env:NAMESPACE).Replace('{{SPRING_DATASOURCE_URL}}', $env:SPRING_DATASOURCE_URL).Replace('{{APP_PAYMENT_ENDPOINT}}', $env:APP_PAYMENT_ENDPOINT).Replace('{{APP_INVENTORY_ENDPOINT}}', $env:APP_INVENTORY_ENDPOINT).Replace('{{APP_NOTIFICATION_ENDPOINT}}', $env:APP_NOTIFICATION_ENDPOINT); Set-Content -Path $f -Value $c -NoNewline"
if !ERRORLEVEL! neq 0 (
    echo Failed to replace placeholders in deployment.yaml
    exit /b 1
)

powershell -NoProfile -Command "$f='kubernetes/service.yaml'; $c=Get-Content -Path $f -Raw; $c=$c.Replace('{{NAMESPACE}}', $env:NAMESPACE); Set-Content -Path $f -Value $c -NoNewline"
if !ERRORLEVEL! neq 0 (
    echo Failed to replace placeholders in service.yaml
    exit /b 1
)

powershell -NoProfile -Command "$f='kubernetes/ingress.yaml'; $c=Get-Content -Path $f -Raw; $c=$c.Replace('{{NAMESPACE}}', $env:NAMESPACE); Set-Content -Path $f -Value $c -NoNewline"
if !ERRORLEVEL! neq 0 (
    echo Failed to replace placeholders in ingress.yaml
    exit /b 1
)

echo Applying namespace

kubectl apply -f kubernetes/namespace.yaml
if !ERRORLEVEL! neq 0 (
    echo Failed to apply namespace.yaml
    exit /b 1
)

echo Applying the credentials Secret

kubectl create secret generic %PROJECT_NAME%-secrets -n %PROJECT_NAME% --from-literal="DB_PASSWORD=%DB_PASSWORD%" --dry-run=client -o yaml > "%TEMP%\resortslite-secret.yaml"
if !ERRORLEVEL! neq 0 (
    echo Failed to render the secrets manifest
    exit /b 1
)
kubectl apply -f "%TEMP%\resortslite-secret.yaml"
if !ERRORLEVEL! neq 0 (
    echo Failed to apply the secrets
    exit /b 1
)
del /q "%TEMP%\resortslite-secret.yaml"

echo Applying the deployment

kubectl apply -f kubernetes/deployment.yaml
if !ERRORLEVEL! neq 0 (
    echo Failed to apply deployment.yaml
    exit /b 1
)

echo Applying the service

kubectl apply -f kubernetes/service.yaml
if !ERRORLEVEL! neq 0 (
    echo Failed to apply service.yaml
    exit /b 1
)

echo Applying the ingress

kubectl apply -f kubernetes/ingress.yaml
if !ERRORLEVEL! neq 0 (
    echo Failed to apply ingress.yaml
    exit /b 1
)

echo Waiting for the rollout

kubectl rollout status deployment/%PROJECT_NAME% -n %PROJECT_NAME%
if !ERRORLEVEL! neq 0 (
    echo Deployment did not become ready. To roll back:
    echo   kubectl rollout undo deployment/%PROJECT_NAME% -n %PROJECT_NAME%
    echo   kubectl rollout status deployment/%PROJECT_NAME% -n %PROJECT_NAME%
    exit /b 1
)

kubectl get pods,svc,ingress -n %PROJECT_NAME%
if !ERRORLEVEL! neq 0 (
    echo kubectl get failed
    exit /b 1
)

kubectl get ingress %PROJECT_NAME%-ingress -n %PROJECT_NAME% -o jsonpath={.status.loadBalancer.ingress[0].hostname} > "%TEMP%\resortslite-host.tmp" 2>nul
set /p INGRESS_HOST=< "%TEMP%\resortslite-host.tmp"
del /q "%TEMP%\resortslite-host.tmp"

echo.
if "!INGRESS_HOST!"=="" (
    echo Ingress host is still pending - the ALB controller may still be provisioning
    echo Check - kubectl get ingress %PROJECT_NAME%-ingress -n %PROJECT_NAME%
) else (
    echo Application host - %INGRESS_HOST%
)

echo Done
