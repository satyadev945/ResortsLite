@echo off
setlocal enabledelayedexpansion
rem Deploys the pushed image to AWS EKS. Run from the repository root: scripts\deploy-image.bat

set NAME=mono-jav-mqqsl-db-er2
set NAMESPACE=mono-jav-mqqsl-db-er2
set DEPLOYMENT_FILE=kubernetes\deployment.yaml
set ORIGINAL_FILE=%TEMP%\deployment-original-%RANDOM%.yaml

where aws >nul 2>&1
if !ERRORLEVEL! neq 0 (echo The AWS CLI is not installed or not in PATH & exit /b 1)
where kubectl >nul 2>&1
if !ERRORLEVEL! neq 0 (echo kubectl is not installed or not in PATH & exit /b 1)

echo === Deploy !NAME! to AWS EKS ===
set /p AWS_REGION="Enter the AWS region (for example us-east-1): "
set /p CLUSTER_NAME="Enter the EKS cluster name: "
set /p IMAGE_URI="Enter the image URI (registry/repository and tag): "
if "!AWS_REGION!"=="" (echo The region is required & exit /b 1)
if "!CLUSTER_NAME!"=="" (echo The cluster name is required & exit /b 1)
if "!IMAGE_URI!"=="" (echo The image URI is required & exit /b 1)

echo A skipped value takes the default of the application
set /p SPRING_DATASOURCE_URL="Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): "
set /p REDIS_HOST="Enter value for REDIS_HOST (or press Enter to skip): "
set /p REDIS_PORT="Enter value for REDIS_PORT (or press Enter to skip): "
set /p REDIS_SSL="Enter value for REDIS_SSL (or press Enter to skip): "
set /p PAYMENT_API_URL="Enter value for PAYMENT_API_URL (or press Enter to skip): "

echo Credentials - the Windows console shows what you type, clear the screen afterwards
set /p DB_USER="Enter value for DB_USER: "
set /p DB_PASSWORD="Enter value for DB_PASSWORD: "
set /p REDIS_PASSWORD="Enter value for REDIS_PASSWORD (or press Enter to skip): "
if "!DB_USER!"=="" (echo DB_USER is required & exit /b 1)
if "!DB_PASSWORD!"=="" (echo DB_PASSWORD is required & exit /b 1)

echo Configuring kubectl for the cluster !CLUSTER_NAME!...
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (echo aws eks update-kubeconfig failed & exit /b 1)
kubectl cluster-info
if !ERRORLEVEL! neq 0 (echo kubectl cannot reach the cluster & exit /b 1)

echo Creating the namespace...
kubectl apply -f kubernetes\namespace.yaml
if !ERRORLEVEL! neq 0 (echo Namespace apply failed & exit /b 1)

echo Creating the Secret !NAME!-secrets...
kubectl create secret generic !NAME!-secrets -n !NAMESPACE! --from-literal=DB_USER="!DB_USER!" --from-literal=DB_PASSWORD="!DB_PASSWORD!" --from-literal=REDIS_PASSWORD="!REDIS_PASSWORD!" --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (echo Secret creation failed & exit /b 1)

echo Filling in the placeholders of !DEPLOYMENT_FILE!...
copy /y "!DEPLOYMENT_FILE!" "!ORIGINAL_FILE!" >nul
powershell -NoProfile -Command "$f='kubernetes\deployment.yaml'; $c=Get-Content -Raw $f; $m=[ordered]@{'{{IMAGE_URI}}'=$env:IMAGE_URI; '{{NAMESPACE}}'=$env:NAMESPACE; '{{SPRING_DATASOURCE_URL}}'=$(if($env:SPRING_DATASOURCE_URL){$env:SPRING_DATASOURCE_URL}else{'jdbc:sqlserver://db-prod.resorts-internal.com:1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true'}); '{{REDIS_HOST}}'=$(if($env:REDIS_HOST){$env:REDIS_HOST}else{'redis'}); '{{REDIS_PORT}}'=$(if($env:REDIS_PORT){$env:REDIS_PORT}else{'6379'}); '{{REDIS_SSL}}'=$(if($env:REDIS_SSL){$env:REDIS_SSL}else{'false'}); '{{PAYMENT_API_URL}}'=$(if($env:PAYMENT_API_URL){$env:PAYMENT_API_URL}else{'http://payment-svc:9090/payments/charge'})}; foreach($k in $m.Keys){ $c=$c.Replace($k,$m[$k]) }; Set-Content -Path $f -Value $c -NoNewline"
if !ERRORLEVEL! neq 0 (
    copy /y "!ORIGINAL_FILE!" "!DEPLOYMENT_FILE!" >nul
    echo Placeholder replacement failed
    exit /b 1
)

echo Applying the manifests...
kubectl apply -f kubernetes\deployment.yaml
set APPLY_STATUS=!ERRORLEVEL!
copy /y "!ORIGINAL_FILE!" "!DEPLOYMENT_FILE!" >nul
del "!ORIGINAL_FILE!" >nul 2>&1
if !APPLY_STATUS! neq 0 (echo Deployment apply failed & exit /b 1)
kubectl apply -f kubernetes\service.yaml
if !ERRORLEVEL! neq 0 (echo Service apply failed & exit /b 1)
kubectl apply -f kubernetes\ingress.yaml
if !ERRORLEVEL! neq 0 (echo Ingress apply failed & exit /b 1)

echo Waiting for the rollout...
kubectl rollout status deployment/!NAME! -n !NAMESPACE! --timeout=300s
if !ERRORLEVEL! neq 0 (
    echo The rollout did not finish
    echo Roll back with kubectl rollout undo deployment/!NAME! -n !NAMESPACE!
    echo Inspect with kubectl describe pods -n !NAMESPACE! and kubectl logs deployment/!NAME! -n !NAMESPACE!
    exit /b 1
)

kubectl get pods,svc,ingress -n !NAMESPACE!

kubectl get ingress !NAME!-ingress -n !NAMESPACE! -o jsonpath="{.status.loadBalancer.ingress[0].hostname}"
echo.
echo The line above is the address of the application load balancer, open it with http and that address
echo The ingress host rule is !NAME!.example.com, point your DNS name to the load balancer
echo To roll back use kubectl rollout undo deployment/!NAME! -n !NAMESPACE!
echo === Deployment finished ===
endlocal
