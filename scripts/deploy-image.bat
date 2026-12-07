@echo off & setlocal enabledelayedexpansion
rem Deploys the pushed ResortsLite image to AWS EKS with kubectl.
rem Run from the repository root with scripts\deploy-image.bat

set "APP_NAME=resortslite"
set "NAMESPACE=resortslite"
set "DEPLOYMENT_FILE=kubernetes\deployment.yaml"
set "TEMPLATE_COPY=%TEMP%\resortslite-deployment-template.yaml"

where aws >nul 2>&1
if !ERRORLEVEL! neq 0 (echo The AWS CLI is required & exit /b 1)
where kubectl >nul 2>&1
if !ERRORLEVEL! neq 0 (echo kubectl is required & exit /b 1)

echo === Deploy !APP_NAME! to AWS EKS ===
set /p AWS_REGION="Enter the AWS region (for example us-east-1): "
set /p CLUSTER_NAME="Enter the EKS cluster name: "
set /p IMAGE_URI="Enter the image URI (registry/repository and tag): "
if "!AWS_REGION!"=="" (echo Region is required & exit /b 1)
if "!CLUSTER_NAME!"=="" (echo Cluster name is required & exit /b 1)
if "!IMAGE_URI!"=="" (echo Image URI is required & exit /b 1)

set /p SPRING_DATASOURCE_URL="Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): "
set /p SPRING_DATASOURCE_USERNAME="Enter value for SPRING_DATASOURCE_USERNAME (or press Enter to skip): "
set /p APP_PAYMENT_ENDPOINT="Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): "
set /p APP_INVENTORY_ENDPOINT="Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): "
set /p APP_NOTIFICATION_ENDPOINT="Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): "
set /p DB_PASSWORD="Enter value for DB_PASSWORD (it is shown while typed): "
if "!DB_PASSWORD!"=="" (echo DB_PASSWORD is required & exit /b 1)

echo Configuring kubectl for cluster !CLUSTER_NAME! in !AWS_REGION!...
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (echo Could not configure kubectl, check the region, the cluster name and your IAM permissions & exit /b 1)
kubectl cluster-info
if !ERRORLEVEL! neq 0 (echo kubectl cannot reach the cluster & exit /b 1)

rem Keep the template so the placeholders are restored at the end
copy /y "!DEPLOYMENT_FILE!" "!TEMPLATE_COPY!" >nul
if !ERRORLEVEL! neq 0 (echo Could not copy the deployment template & exit /b 1)

echo Filling in the deployment placeholders...
for %%V in (IMAGE_URI NAMESPACE SPRING_DATASOURCE_URL SPRING_DATASOURCE_USERNAME APP_PAYMENT_ENDPOINT APP_INVENTORY_ENDPOINT APP_NOTIFICATION_ENDPOINT) do (
    set "PH_NAME=%%V"
    powershell -NoProfile -Command "$n=[Environment]::GetEnvironmentVariable('PH_NAME'); $v=[Environment]::GetEnvironmentVariable($n); if ($v -eq $null) { $v='' }; $f='kubernetes\deployment.yaml'; $c=[IO.File]::ReadAllText($f); $c=$c.Replace('{{'+$n+'}}',$v); [IO.File]::WriteAllText($f,$c)"
    if !ERRORLEVEL! neq 0 (echo Placeholder replacement failed & goto :fail)
)

echo Applying the namespace...
kubectl apply -f kubernetes\namespace.yaml
if !ERRORLEVEL! neq 0 (echo Namespace apply failed & goto :fail)

echo Creating the secret !APP_NAME!-secrets...
kubectl create secret generic !APP_NAME!-secrets -n !NAMESPACE! --from-literal=DB_PASSWORD="!DB_PASSWORD!" --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (echo Secret creation failed & goto :fail)

echo Applying the deployment, service and ingress...
kubectl apply -f kubernetes\deployment.yaml
if !ERRORLEVEL! neq 0 (echo Deployment apply failed & goto :fail)
kubectl apply -f kubernetes\service.yaml
if !ERRORLEVEL! neq 0 (echo Service apply failed & goto :fail)
kubectl apply -f kubernetes\ingress.yaml
if !ERRORLEVEL! neq 0 (echo Ingress apply failed & goto :fail)

echo Waiting for the rollout...
kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE! --timeout=300s
if !ERRORLEVEL! neq 0 (
    echo The rollout did not finish
    echo Inspect with kubectl describe pods -n !NAMESPACE! and kubectl logs deployment/!APP_NAME! -n !NAMESPACE!
    echo Roll back with kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
    goto :fail
)

kubectl get pods,svc,ingress -n !NAMESPACE!
echo Get the application URL with kubectl get ingress !APP_NAME!-ingress -n !NAMESPACE! (the ADDRESS column, health at /actuator/health)
echo Rollback if needed with kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!

copy /y "!TEMPLATE_COPY!" "!DEPLOYMENT_FILE!" >nul
del "!TEMPLATE_COPY!" >nul 2>&1
echo Deployment finished
endlocal
exit /b 0

:fail
if exist "!TEMPLATE_COPY!" (
    copy /y "!TEMPLATE_COPY!" "!DEPLOYMENT_FILE!" >nul
    del "!TEMPLATE_COPY!" >nul 2>&1
)
exit /b 1
