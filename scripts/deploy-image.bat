@echo off & setlocal enabledelayedexpansion
rem Deploys the pushed ResortsLite image to AWS EKS with kubectl.
rem Run from the repository root: scripts\deploy-image.bat

set "APP_NAME=resortslite"
set "NAMESPACE=resortslite"

where aws >nul 2>&1
if !ERRORLEVEL! neq 0 (echo The AWS CLI is required & exit /b 1)
where kubectl >nul 2>&1
if !ERRORLEVEL! neq 0 (echo kubectl is required & exit /b 1)

echo === ResortsLite deploy to AWS EKS ===
set /p AWS_REGION="Enter AWS region (for example us-east-1): "
set /p CLUSTER_NAME="Enter EKS cluster name: "
set /p IMAGE_URI="Enter the full image URI (registry/repository:tag): "

if "!AWS_REGION!"=="" (echo Region is required & exit /b 1)
if "!CLUSTER_NAME!"=="" (echo Cluster name is required & exit /b 1)
if "!IMAGE_URI!"=="" (echo Image URI is required & exit /b 1)

set /p APP_PAYMENT_ENDPOINT="Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): "
set /p APP_INVENTORY_ENDPOINT="Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): "
set /p APP_NOTIFICATION_ENDPOINT="Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): "
if "!APP_PAYMENT_ENDPOINT!"=="" set "APP_PAYMENT_ENDPOINT=http://payment-svc.internal:9090/charge"
if "!APP_INVENTORY_ENDPOINT!"=="" set "APP_INVENTORY_ENDPOINT=http://inventory-svc.internal:8081/rooms"
if "!APP_NOTIFICATION_ENDPOINT!"=="" set "APP_NOTIFICATION_ENDPOINT=http://notify.internal:7070/send"

rem The application has no credential, so no Secret is created.

echo Configuring kubectl for the EKS cluster...
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (echo Could not configure kubectl & exit /b 1)
kubectl cluster-info
if !ERRORLEVEL! neq 0 (echo Cluster is not reachable & exit /b 1)

echo Replacing the placeholders...
set "DEPLOY_FILE=kubernetes\deployment.yaml"
powershell -NoProfile -Command "$f = $env:DEPLOY_FILE; (Get-Content $f -Raw).Replace('{{IMAGE_URI}}', $env:IMAGE_URI).Replace('{{NAMESPACE}}', $env:NAMESPACE).Replace('{{APP_PAYMENT_ENDPOINT}}', $env:APP_PAYMENT_ENDPOINT).Replace('{{APP_INVENTORY_ENDPOINT}}', $env:APP_INVENTORY_ENDPOINT).Replace('{{APP_NOTIFICATION_ENDPOINT}}', $env:APP_NOTIFICATION_ENDPOINT) | Set-Content -NoNewline $f"
if !ERRORLEVEL! neq 0 (echo Placeholder replacement failed & exit /b 1)

echo Applying the namespace...
kubectl apply -f kubernetes\namespace.yaml
if !ERRORLEVEL! neq 0 (echo Namespace apply failed & exit /b 1)

echo Creating the ConfigMap with the container paths...
(
echo app.report.base-path=/app/reports/
echo app.backup.path=/app/backups/
) > "%TEMP%\resortslite-application.properties"
kubectl create configmap !APP_NAME!-spring-config -n !NAMESPACE! --from-file=application.properties="%TEMP%\resortslite-application.properties" --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (echo ConfigMap apply failed & exit /b 1)
del "%TEMP%\resortslite-application.properties"

echo Applying the deployment, service and ingress...
kubectl apply -f kubernetes\deployment.yaml
if !ERRORLEVEL! neq 0 (echo Deployment apply failed & exit /b 1)
kubectl apply -f kubernetes\service.yaml
if !ERRORLEVEL! neq 0 (echo Service apply failed & exit /b 1)
kubectl apply -f kubernetes\ingress.yaml
if !ERRORLEVEL! neq 0 (echo Ingress apply failed & exit /b 1)

echo Waiting for the rollout...
kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE! --timeout=300s
if !ERRORLEVEL! neq 0 (
    echo The rollout failed. Roll back with kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
    exit /b 1
)

kubectl get pods,svc,ingress -n !NAMESPACE!
echo Get the application URL with kubectl get ingress !APP_NAME!-ingress -n !NAMESPACE!
echo Deployment finished.
endlocal
