@echo off & setlocal enabledelayedexpansion
rem Deploy the pushed image to AWS EKS. Run from the repository root: scripts\deploy-image.bat

set "APP_NAME=resortslite"
set "NAMESPACE=resortslite"

echo === Deploy !APP_NAME! to AWS EKS ===

where aws >nul 2>&1
if !ERRORLEVEL! neq 0 (echo The AWS CLI is required & exit /b 1)
where kubectl >nul 2>&1
if !ERRORLEVEL! neq 0 (echo kubectl is required & exit /b 1)

set /p AWS_REGION="Enter the AWS region (for example us-east-1): "
set /p CLUSTER_NAME="Enter the EKS cluster name: "
set /p IMAGE_URI="Enter the image URI (registry/repository and tag): "
if "!AWS_REGION!"=="" (echo The region is required & exit /b 1)
if "!CLUSTER_NAME!"=="" (echo The cluster name is required & exit /b 1)
if "!IMAGE_URI!"=="" (echo The image URI is required & exit /b 1)

set /p SPRING_PROFILES_ACTIVE="Enter value for SPRING_PROFILES_ACTIVE (or press Enter to skip): "
if "!SPRING_PROFILES_ACTIVE!"=="" set "SPRING_PROFILES_ACTIVE=default"
set /p SPRING_DATASOURCE_URL="Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): "
set /p APP_PAYMENT_ENDPOINT="Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): "
set /p APP_INVENTORY_ENDPOINT="Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): "
set /p APP_NOTIFICATION_ENDPOINT="Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): "

set /p DB_USERNAME="Enter the database username (DB_USERNAME): "
set /p DB_PASSWORD="Enter the database password (DB_PASSWORD): "
if "!DB_USERNAME!"=="" (echo DB_USERNAME is required & exit /b 1)
if "!DB_PASSWORD!"=="" (echo DB_PASSWORD is required & exit /b 1)

echo Configuring kubectl
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (echo Could not configure kubectl & exit /b 1)
kubectl cluster-info
if !ERRORLEVEL! neq 0 (echo Cluster is not reachable & exit /b 1)

echo Applying the namespace
kubectl apply -f kubernetes/namespace.yaml
if !ERRORLEVEL! neq 0 (echo Namespace failed & exit /b 1)

echo Creating the Secret
kubectl create secret generic !APP_NAME!-secrets -n !NAMESPACE! --from-literal=DB_USERNAME=!DB_USERNAME! --from-literal=DB_PASSWORD=!DB_PASSWORD! --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (echo Secret creation failed & exit /b 1)

echo Filling in the placeholders
powershell -NoProfile -Command "$k=[string][char]58; $f='kubernetes/deployment.yaml'; $u=$env:SPRING_DATASOURCE_URL; if(-not $u){$u=('jdbc{0}sqlserver{0}//db-prod.resorts-internal.com{0}1433;databaseName=ResortsDB;encrypt=false;trustServerCertificate=true' -f $k)}; $p=$env:APP_PAYMENT_ENDPOINT; if(-not $p){$p=('http{0}//payment-svc.internal{0}9090/charge' -f $k)}; $i=$env:APP_INVENTORY_ENDPOINT; if(-not $i){$i=('http{0}//inventory-svc.internal{0}8081/rooms' -f $k)}; $n=$env:APP_NOTIFICATION_ENDPOINT; if(-not $n){$n=('http{0}//notify.internal{0}7070/send' -f $k)}; $c=Get-Content -Raw $f; $c=$c.Replace('{{IMAGE_URI}}',$env:IMAGE_URI).Replace('{{NAMESPACE}}',$env:NAMESPACE).Replace('{{SPRING_PROFILES_ACTIVE}}',$env:SPRING_PROFILES_ACTIVE).Replace('{{SPRING_DATASOURCE_URL}}',$u).Replace('{{APP_PAYMENT_ENDPOINT}}',$p).Replace('{{APP_INVENTORY_ENDPOINT}}',$i).Replace('{{APP_NOTIFICATION_ENDPOINT}}',$n); Set-Content -NoNewline $f $c"
if !ERRORLEVEL! neq 0 (echo Placeholder replacement failed & exit /b 1)

echo Applying the deployment, service and ingress
kubectl apply -f kubernetes/deployment.yaml
if !ERRORLEVEL! neq 0 (echo Deployment failed & exit /b 1)
kubectl apply -f kubernetes/service.yaml
if !ERRORLEVEL! neq 0 (echo Service failed & exit /b 1)
kubectl apply -f kubernetes/ingress.yaml
if !ERRORLEVEL! neq 0 (echo Ingress failed & exit /b 1)

echo Waiting for the rollout
kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE! --timeout=300s
if !ERRORLEVEL! neq 0 (
    echo The rollout failed. To roll back run kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
    echo To inspect run kubectl describe pods -n !NAMESPACE!
    exit /b 1
)

kubectl get pods,svc,ingress -n !NAMESPACE!
echo Get the application URL with kubectl get ingress !APP_NAME!-ingress -n !NAMESPACE! (host rule resortslite.example.com)
echo Rollback if needed with kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
endlocal
