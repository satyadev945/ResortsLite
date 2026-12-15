@echo off
setlocal enabledelayedexpansion

echo AWS EKS Image Deployment - ResdpMono

set "PROJECT_NAME=resdpmono"
set "NAMESPACE=resdpmono"
set "SECRET_NAME=resdpmono-secrets"
set "INGRESS_NAME=resdpmono-ingress"

set /p AWS_REGION="Enter AWS region: "
if "!AWS_REGION!"=="" (
  echo AWS region is required
  exit /b 1
)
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

echo Configuring kubectl for the EKS cluster ...
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (
  echo Failed to update kubeconfig for the EKS cluster
  exit /b 1
)

kubectl cluster-info
if !ERRORLEVEL! neq 0 (
  echo kubectl could not reach the cluster
  exit /b 1
)

set /p DB_URL="Enter value for DB_URL (or press Enter to skip): "
set /p APP_PAYMENT_ENDPOINT="Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): "
set /p APP_INVENTORY_ENDPOINT="Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): "
set /p APP_NOTIFICATION_ENDPOINT="Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): "
set /p DB_USERNAME="Enter value for DB_USERNAME: "
if "!DB_USERNAME!"=="" (
  echo DB_USERNAME is required
  exit /b 1
)
set /p DB_PASSWORD="Enter value for DB_PASSWORD: "
if "!DB_PASSWORD!"=="" (
  echo DB_PASSWORD is required
  exit /b 1
)

echo Replacing placeholders ...
set "P_NAMESPACE=!NAMESPACE!"
set "P_IMAGE_URI=!IMAGE_URI!"
set "P_DB_URL=!DB_URL!"
set "P_APP_PAYMENT_ENDPOINT=!APP_PAYMENT_ENDPOINT!"
set "P_APP_INVENTORY_ENDPOINT=!APP_INVENTORY_ENDPOINT!"
set "P_APP_NOTIFICATION_ENDPOINT=!APP_NOTIFICATION_ENDPOINT!"
powershell -NoProfile -Command "$files = @('kubernetes/namespace.yaml','kubernetes/deployment.yaml','kubernetes/service.yaml','kubernetes/ingress.yaml'); foreach ($file in $files) { $c = Get-Content $file -Raw; $c = $c.Replace('{{NAMESPACE}}', $env:P_NAMESPACE); Set-Content -Path $file -Value $c -NoNewline }; $dp = 'kubernetes/deployment.yaml'; $d = Get-Content $dp -Raw; $d = $d.Replace('{{IMAGE_URI}}', $env:P_IMAGE_URI); $d = $d.Replace('{{DB_URL}}', $env:P_DB_URL); $d = $d.Replace('{{APP_PAYMENT_ENDPOINT}}', $env:P_APP_PAYMENT_ENDPOINT); $d = $d.Replace('{{APP_INVENTORY_ENDPOINT}}', $env:P_APP_INVENTORY_ENDPOINT); $d = $d.Replace('{{APP_NOTIFICATION_ENDPOINT}}', $env:P_APP_NOTIFICATION_ENDPOINT); Set-Content -Path $dp -Value $d -NoNewline"

echo Applying namespace ...
kubectl apply -f kubernetes/namespace.yaml
if !ERRORLEVEL! neq 0 (
  echo Failed to apply the namespace
  exit /b 1
)

echo Creating secret ...
kubectl create secret generic !SECRET_NAME! -n !NAMESPACE! --from-literal=DB_USERNAME=!DB_USERNAME! --from-literal=DB_PASSWORD=!DB_PASSWORD! --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (
  echo Failed to create the secret
  exit /b 1
)

echo Applying deployment ...
kubectl apply -f kubernetes/deployment.yaml
if !ERRORLEVEL! neq 0 (
  echo Failed to apply the deployment
  exit /b 1
)

echo Applying service ...
kubectl apply -f kubernetes/service.yaml
if !ERRORLEVEL! neq 0 (
  echo Failed to apply the service
  exit /b 1
)

echo Applying ingress ...
kubectl apply -f kubernetes/ingress.yaml
if !ERRORLEVEL! neq 0 (
  echo Failed to apply the ingress
  exit /b 1
)

echo Waiting for the rollout ...
kubectl rollout status deployment/!PROJECT_NAME! -n !NAMESPACE!
if !ERRORLEVEL! neq 0 (
  echo The deployment did not become ready
  echo Rollback - kubectl rollout undo deployment/!PROJECT_NAME! -n !NAMESPACE!
  exit /b 1
)

kubectl get pods,svc,ingress -n !NAMESPACE!

set "ALB_HOST="
kubectl get ingress !INGRESS_NAME! -n !NAMESPACE! -o jsonpath="{.status.loadBalancer.ingress[0].hostname}" > "%TEMP%\resdpmono_ingress.tmp"
set /p ALB_HOST_RAW=< "%TEMP%\resdpmono_ingress.tmp"
del /q "%TEMP%\resdpmono_ingress.tmp" 2>nul
if not "!ALB_HOST_RAW!"=="" (
  echo Application URL - http://!ALB_HOST_RAW!
) else (
  echo Application ingress host - resdpmono.example.com
  echo The load balancer is still provisioning
)

echo Done
