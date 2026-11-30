@echo off
setlocal enabledelayedexpansion

REM Deploy script for ResortsLite to AWS EKS

REM Ask for AWS details
set /p AWS_REGION="Enter AWS region (e.g., us-east-1): "
set /p CLUSTER_NAME="Enter EKS cluster name: "
set /p IMAGE_URI="Enter the full image URI (e.g., 123456789012.dkr.ecr.us-east-1.amazonaws.com/resorts-lite:latest): "

echo === Deploying ResortsLite to EKS ===
echo Region: !AWS_REGION!
echo Cluster: !CLUSTER_NAME!
echo Image: !IMAGE_URI!
echo.

REM Configure kubectl for the EKS cluster
echo Configuring kubectl for EKS cluster...
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (
    echo Failed to configure kubectl for EKS cluster
    exit /b 1
)

REM Check cluster connectivity
echo Checking cluster connectivity...
kubectl cluster-info
if !ERRORLEVEL! neq 0 (
    echo Failed to connect to cluster
    exit /b 1
)

REM Collect environment variable values for non-credential config
echo.
echo Enter values for environment variables (press Enter to skip and use defaults):
set /p DB_URL_VAL="Enter DB_URL (or press Enter to skip): "
set /p REDIS_HOST_VAL="Enter REDIS_HOST (or press Enter to skip): "
set /p REDIS_PORT_VAL="Enter REDIS_PORT (or press Enter to skip): "
set /p REDIS_SSL_VAL="Enter REDIS_SSL (or press Enter to skip): "
set /p PAYMENT_API_VAL="Enter PAYMENT_API (or press Enter to skip): "
set /p PAYMENT_ENDPOINT_VAL="Enter PAYMENT_ENDPOINT (or press Enter to skip): "
set /p INVENTORY_ENDPOINT_VAL="Enter INVENTORY_ENDPOINT (or press Enter to skip): "
set /p NOTIFICATION_ENDPOINT_VAL="Enter NOTIFICATION_ENDPOINT (or press Enter to skip): "
set /p REPORT_PATH_VAL="Enter REPORT_PATH (or press Enter to skip): "
set /p BACKUP_PATH_VAL="Enter BACKUP_PATH (or press Enter to skip): "

REM Collect credential values (silently)
echo.
echo Enter credential values (input will not be echoed):
set /p DB_USER_VAL="Enter DB_USER: "
set /p DB_PASSWORD_VAL="Enter DB_PASSWORD: "
set /p REDIS_PASSWORD_VAL="Enter REDIS_PASSWORD: "

REM Apply namespace
echo Applying namespace...
kubectl apply -f kubernetes\namespace.yaml
if !ERRORLEVEL! neq 0 (
    echo Failed to apply namespace
    exit /b 1
)

REM Create Secret for credentials
echo Creating Kubernetes Secret for credentials...
kubectl create secret generic resorts-lite-secrets -n resorts-lite --from-literal=db-user=!DB_USER_VAL! --from-literal=db-password=!DB_PASSWORD_VAL! --from-literal=redis-password=!REDIS_PASSWORD_VAL! --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (
    echo Failed to create secret
    exit /b 1
)

REM Replace placeholders in deployment.yaml using PowerShell
echo Replacing placeholders in deployment.yaml...
powershell -Command "(gc kubernetes\deployment.yaml) -replace '{{IMAGE_URI}}', '!IMAGE_URI!' | Out-File -encoding UTF8 kubernetes\deployment.yaml.tmp"
powershell -Command "(gc kubernetes\deployment.yaml.tmp) -replace '{{DB_URL}}', '!DB_URL_VAL!' | Out-File -encoding UTF8 kubernetes\deployment.yaml.tmp2"
powershell -Command "(gc kubernetes\deployment.yaml.tmp2) -replace '{{REDIS_HOST}}', '!REDIS_HOST_VAL!' | Out-File -encoding UTF8 kubernetes\deployment.yaml.tmp"
powershell -Command "(gc kubernetes\deployment.yaml.tmp) -replace '{{REDIS_PORT}}', '!REDIS_PORT_VAL!' | Out-File -encoding UTF8 kubernetes\deployment.yaml.tmp2"
powershell -Command "(gc kubernetes\deployment.yaml.tmp2) -replace '{{REDIS_SSL}}', '!REDIS_SSL_VAL!' | Out-File -encoding UTF8 kubernetes\deployment.yaml.tmp"
powershell -Command "(gc kubernetes\deployment.yaml.tmp) -replace '{{PAYMENT_API}}', '!PAYMENT_API_VAL!' | Out-File -encoding UTF8 kubernetes\deployment.yaml.tmp2"
powershell -Command "(gc kubernetes\deployment.yaml.tmp2) -replace '{{PAYMENT_ENDPOINT}}', '!PAYMENT_ENDPOINT_VAL!' | Out-File -encoding UTF8 kubernetes\deployment.yaml.tmp"
powershell -Command "(gc kubernetes\deployment.yaml.tmp) -replace '{{INVENTORY_ENDPOINT}}', '!INVENTORY_ENDPOINT_VAL!' | Out-File -encoding UTF8 kubernetes\deployment.yaml.tmp2"
powershell -Command "(gc kubernetes\deployment.yaml.tmp2) -replace '{{NOTIFICATION_ENDPOINT}}', '!NOTIFICATION_ENDPOINT_VAL!' | Out-File -encoding UTF8 kubernetes\deployment.yaml.tmp"
powershell -Command "(gc kubernetes\deployment.yaml.tmp) -replace '{{REPORT_PATH}}', '!REPORT_PATH_VAL!' | Out-File -encoding UTF8 kubernetes\deployment.yaml.tmp2"
powershell -Command "(gc kubernetes\deployment.yaml.tmp2) -replace '{{BACKUP_PATH}}', '!BACKUP_PATH_VAL!' | Out-File -encoding UTF8 kubernetes\deployment.yaml"

REM Clean up temp files
del kubernetes\deployment.yaml.tmp 2>nul
del kubernetes\deployment.yaml.tmp2 2>nul

REM Apply deployment, service, and ingress
echo Applying deployment...
kubectl apply -f kubernetes\deployment.yaml
if !ERRORLEVEL! neq 0 (
    echo Failed to apply deployment
    exit /b 1
)

echo Applying service...
kubectl apply -f kubernetes\service.yaml
if !ERRORLEVEL! neq 0 (
    echo Failed to apply service
    exit /b 1
)

echo Applying ingress...
kubectl apply -f kubernetes\ingress.yaml
if !ERRORLEVEL! neq 0 (
    echo Failed to apply ingress
    exit /b 1
)

REM Wait for deployment to be ready
echo Waiting for deployment rollout to complete...
kubectl rollout status deployment\resorts-lite -n resorts-lite
if !ERRORLEVEL! neq 0 (
    echo Deployment rollout failed
    echo To rollback, run: kubectl rollout undo deployment\resorts-lite -n resorts-lite
    exit /b 1
)

REM Show resources
echo.
echo === Deployment Status ===
kubectl get pods,svc,ingress -n resorts-lite

REM Show application URL
echo.
echo === Application URL ===
echo Your application should be accessible at: https://resorts-lite.example.com
echo.
echo === Deployment Complete ===
echo To rollback, run: kubectl rollout undo deployment\resorts-lite -n resorts-lite

endlocal
