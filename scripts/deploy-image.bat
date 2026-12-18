@echo off & setlocal enabledelayedexpansion
rem Deploys the pushed image of test-con-app-db to AWS EKS with kubectl.
rem Run from the repository root with scripts\deploy-image.bat

set "APP_NAME=test-con-app-db"
set "NAMESPACE=test-con-app-db"

where aws >nul 2>&1
if !ERRORLEVEL! neq 0 (echo The AWS CLI is required & exit /b 1)
where kubectl >nul 2>&1
if !ERRORLEVEL! neq 0 (echo kubectl is required & exit /b 1)

echo AWS EKS deployment of !APP_NAME!
set /p AWS_REGION="Enter the AWS region, for example us-east-1: "
set /p CLUSTER_NAME="Enter the EKS cluster name: "
set /p IMAGE_URI="Enter the image URI, with registry, repository and tag: "
set /p EFS_FILE_SYSTEM_ID="Enter the EFS file system ID for the data volume: "

if "!AWS_REGION!"=="" (echo The region is required & exit /b 1)
if "!CLUSTER_NAME!"=="" (echo The cluster name is required & exit /b 1)
if "!IMAGE_URI!"=="" (echo The image URI is required & exit /b 1)
if "!EFS_FILE_SYSTEM_ID!"=="" (echo The EFS file system ID is required & exit /b 1)

rem A skipped variable keeps the value of application.properties
set "SPRING_PROFILES_ACTIVE=default"
set "SPRING_DATASOURCE_URL=jdbc:oracle:thin:@db-prod.resorts-internal.com:1521:ORCL"
set "APP_PAYMENT_ENDPOINT=http://payment-svc.internal:9090/charge"
set "APP_INVENTORY_ENDPOINT=http://inventory-svc.internal:8081/rooms"
set "APP_NOTIFICATION_ENDPOINT=http://notify.internal:7070/send"
set "IN_VALUE="
set /p IN_VALUE="Enter value for SPRING_PROFILES_ACTIVE (or press Enter to skip): "
if not "!IN_VALUE!"=="" set "SPRING_PROFILES_ACTIVE=!IN_VALUE!"
set "IN_VALUE="
set /p IN_VALUE="Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): "
if not "!IN_VALUE!"=="" set "SPRING_DATASOURCE_URL=!IN_VALUE!"
set "IN_VALUE="
set /p IN_VALUE="Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): "
if not "!IN_VALUE!"=="" set "APP_PAYMENT_ENDPOINT=!IN_VALUE!"
set "IN_VALUE="
set /p IN_VALUE="Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): "
if not "!IN_VALUE!"=="" set "APP_INVENTORY_ENDPOINT=!IN_VALUE!"
set "IN_VALUE="
set /p IN_VALUE="Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): "
if not "!IN_VALUE!"=="" set "APP_NOTIFICATION_ENDPOINT=!IN_VALUE!"

set /p DB_USERNAME="Enter the database user name (DB_USERNAME): "
set /p DB_PASSWORD="Enter the database password (DB_PASSWORD), it is shown while you type: "
if "!DB_USERNAME!"=="" (echo DB_USERNAME is required & exit /b 1)
if "!DB_PASSWORD!"=="" (echo DB_PASSWORD is required & exit /b 1)

echo Configuring kubectl for the cluster !CLUSTER_NAME!
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (echo Could not configure kubectl for the cluster & exit /b 1)
kubectl cluster-info
if !ERRORLEVEL! neq 0 (echo kubectl cannot reach the cluster & exit /b 1)

rem Work on a copy so that the manifests in the repository keep their placeholders
set "WORK_DIR=%TEMP%\!APP_NAME!-k8s-%RANDOM%"
mkdir "!WORK_DIR!"
copy /y kubernetes\*.yaml "!WORK_DIR!\" >nul
if !ERRORLEVEL! neq 0 (echo Could not copy the manifests & exit /b 1)

powershell -NoProfile -Command "Get-ChildItem -Path $env:WORK_DIR -Filter *.yaml | ForEach-Object { $c = Get-Content -Raw $_.FullName; $c = $c.Replace('{{IMAGE_URI}}', $env:IMAGE_URI).Replace('{{NAMESPACE}}', $env:NAMESPACE).Replace('{{EFS_FILE_SYSTEM_ID}}', $env:EFS_FILE_SYSTEM_ID).Replace('{{SPRING_PROFILES_ACTIVE}}', $env:SPRING_PROFILES_ACTIVE).Replace('{{SPRING_DATASOURCE_URL}}', $env:SPRING_DATASOURCE_URL).Replace('{{APP_PAYMENT_ENDPOINT}}', $env:APP_PAYMENT_ENDPOINT).Replace('{{APP_INVENTORY_ENDPOINT}}', $env:APP_INVENTORY_ENDPOINT).Replace('{{APP_NOTIFICATION_ENDPOINT}}', $env:APP_NOTIFICATION_ENDPOINT); [System.IO.File]::WriteAllText($_.FullName, $c) }"
if !ERRORLEVEL! neq 0 (echo Could not fill in the placeholders & exit /b 1)

echo Applying the namespace
kubectl apply -f "!WORK_DIR!\namespace.yaml"
if !ERRORLEVEL! neq 0 (echo Could not apply namespace.yaml & exit /b 1)

echo Creating the Secret !APP_NAME!-secrets
kubectl create secret generic !APP_NAME!-secrets -n !NAMESPACE! --from-literal=DB_USERNAME="!DB_USERNAME!" --from-literal=DB_PASSWORD="!DB_PASSWORD!" --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (echo Could not create the Secret & exit /b 1)

echo Applying the EFS storage class and the persistent volume claim
kubectl apply -f "!WORK_DIR!\storageclass.yaml"
if !ERRORLEVEL! neq 0 (echo Could not apply storageclass.yaml & exit /b 1)
kubectl apply -f "!WORK_DIR!\pvc.yaml"
if !ERRORLEVEL! neq 0 (echo Could not apply pvc.yaml & exit /b 1)

echo Applying the deployment, the service and the ingress
kubectl apply -f "!WORK_DIR!\deployment.yaml"
if !ERRORLEVEL! neq 0 (echo Could not apply deployment.yaml & exit /b 1)
kubectl apply -f "!WORK_DIR!\service.yaml"
if !ERRORLEVEL! neq 0 (echo Could not apply service.yaml & exit /b 1)
kubectl apply -f "!WORK_DIR!\ingress.yaml"
if !ERRORLEVEL! neq 0 (echo Could not apply ingress.yaml & exit /b 1)

echo Waiting for the rollout
kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE! --timeout=300s
if !ERRORLEVEL! neq 0 (
  echo The rollout failed. To go back to the previous version run
  echo   kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
  echo To look into the failure run
  echo   kubectl describe pods -n !NAMESPACE!
  echo   kubectl logs deployment/!APP_NAME! -n !NAMESPACE!
  exit /b 1
)

kubectl get pods,svc,ingress -n !NAMESPACE!
echo The application URL is the address of the load balancer shown for the ingress above.
echo The ingress rule matches the host !APP_NAME!.example.com, so point its DNS name at the load balancer.

rmdir /s /q "!WORK_DIR!"
echo Deployment finished.
endlocal
