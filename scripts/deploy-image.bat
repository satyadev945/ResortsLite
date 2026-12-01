@echo off
setlocal enabledelayedexpansion

:: ============================================================
:: deploy-image.bat — Deploy ResortsLite to AWS EKS (Windows)
:: ============================================================

set APP_NAME=resortslite
set NAMESPACE=resortslite
set K8S_DIR=kubernetes
set TEMP_DIR=%TEMP%\resortslite-k8s-deploy

echo ==============================================
echo   ResortsLite - AWS EKS Deployment
echo ==============================================

:: -------------------------------------------------------
:: Collect deployment inputs
:: -------------------------------------------------------
set /p AWS_REGION="Enter AWS Region (e.g. us-east-1): "
if "!AWS_REGION!"=="" (
    echo ERROR: AWS Region is required.
    exit /b 1
)

set /p CLUSTER_NAME="Enter EKS Cluster Name: "
if "!CLUSTER_NAME!"=="" (
    echo ERROR: EKS Cluster Name is required.
    exit /b 1
)

set /p IMAGE_URI="Enter full Docker image URI (e.g. 123456789.dkr.ecr.us-east-1.amazonaws.com/resortslite:latest): "
if "!IMAGE_URI!"=="" (
    echo ERROR: Docker image URI is required.
    exit /b 1
)

echo.
echo --- Application Environment Variables ---
echo Press Enter to skip any variable.
echo.

set /p REDIS_HOST_VAL="Enter REDIS_HOST (ElastiCache endpoint): "
set /p REDIS_PORT_VAL="Enter REDIS_PORT [6379]: "
if "!REDIS_PORT_VAL!"=="" set REDIS_PORT_VAL=6379
set /p REDIS_SSL_VAL="Enter REDIS_SSL [false]: "
if "!REDIS_SSL_VAL!"=="" set REDIS_SSL_VAL=false

set /p DB_URL_VAL="Enter SPRING_DATASOURCE_URL (SQL Server JDBC URL): "
set /p PAYMENT_API_VAL="Enter PAYMENT_API_URL: "
set /p APP_PAYMENT_VAL="Enter APP_PAYMENT_ENDPOINT: "
set /p APP_INVENTORY_VAL="Enter APP_INVENTORY_ENDPOINT: "
set /p APP_NOTIFICATION_VAL="Enter APP_NOTIFICATION_ENDPOINT: "
set /p REPORT_PATH_VAL="Enter REPORT_BASE_PATH [/var/legacy/reports]: "
if "!REPORT_PATH_VAL!"=="" set REPORT_PATH_VAL=/var/legacy/reports
set /p BACKUP_PATH_VAL="Enter BACKUP_PATH [/backups/nightly]: "
if "!BACKUP_PATH_VAL!"=="" set BACKUP_PATH_VAL=/backups/nightly

:: -------------------------------------------------------
:: Configure kubectl for EKS
:: -------------------------------------------------------
echo.
echo Configuring kubectl for EKS cluster: !CLUSTER_NAME! ...
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (
    echo ERROR: Failed to configure kubectl.
    exit /b 1
)

echo Verifying cluster connectivity...
kubectl cluster-info
if !ERRORLEVEL! neq 0 (
    echo ERROR: Cannot connect to EKS cluster.
    exit /b 1
)

:: -------------------------------------------------------
:: Copy manifests to temp directory for substitution
:: -------------------------------------------------------
echo.
echo Preparing Kubernetes manifests...
if exist "!TEMP_DIR!" rmdir /s /q "!TEMP_DIR!"
xcopy /e /i /q "!K8S_DIR!" "!TEMP_DIR!" >nul
if !ERRORLEVEL! neq 0 (
    echo ERROR: Failed to copy manifests.
    exit /b 1
)

set DEPLOY_FILE=!TEMP_DIR!\deployment.yaml

:: Use PowerShell for sed-like substitution on Windows
powershell -Command "(Get-Content '!DEPLOY_FILE!') -replace '\{\{IMAGE_URI\}\}','!IMAGE_URI!' | Set-Content '!DEPLOY_FILE!'"
powershell -Command "(Get-Content '!DEPLOY_FILE!') -replace '\{\{REDIS_HOST\}\}','!REDIS_HOST_VAL!' | Set-Content '!DEPLOY_FILE!'"
powershell -Command "(Get-Content '!DEPLOY_FILE!') -replace '\{\{REDIS_PORT\}\}','!REDIS_PORT_VAL!' | Set-Content '!DEPLOY_FILE!'"
powershell -Command "(Get-Content '!DEPLOY_FILE!') -replace '\{\{REDIS_SSL\}\}','!REDIS_SSL_VAL!' | Set-Content '!DEPLOY_FILE!'"
powershell -Command "(Get-Content '!DEPLOY_FILE!') -replace '\{\{SPRING_DATASOURCE_URL\}\}','!DB_URL_VAL!' | Set-Content '!DEPLOY_FILE!'"
powershell -Command "(Get-Content '!DEPLOY_FILE!') -replace '\{\{PAYMENT_API_URL\}\}','!PAYMENT_API_VAL!' | Set-Content '!DEPLOY_FILE!'"
powershell -Command "(Get-Content '!DEPLOY_FILE!') -replace '\{\{APP_PAYMENT_ENDPOINT\}\}','!APP_PAYMENT_VAL!' | Set-Content '!DEPLOY_FILE!'"
powershell -Command "(Get-Content '!DEPLOY_FILE!') -replace '\{\{APP_INVENTORY_ENDPOINT\}\}','!APP_INVENTORY_VAL!' | Set-Content '!DEPLOY_FILE!'"
powershell -Command "(Get-Content '!DEPLOY_FILE!') -replace '\{\{APP_NOTIFICATION_ENDPOINT\}\}','!APP_NOTIFICATION_VAL!' | Set-Content '!DEPLOY_FILE!'"
powershell -Command "(Get-Content '!DEPLOY_FILE!') -replace '\{\{REPORT_BASE_PATH\}\}','!REPORT_PATH_VAL!' | Set-Content '!DEPLOY_FILE!'"
powershell -Command "(Get-Content '!DEPLOY_FILE!') -replace '\{\{BACKUP_PATH\}\}','!BACKUP_PATH_VAL!' | Set-Content '!DEPLOY_FILE!'"

:: -------------------------------------------------------
:: Apply manifests in order
:: -------------------------------------------------------
echo.
echo Applying Kubernetes manifests...

echo [1/4] Applying namespace...
kubectl apply -f "!TEMP_DIR!\namespace.yaml"
if !ERRORLEVEL! neq 0 (
    echo ERROR: Failed to apply namespace.
    exit /b 1
)

echo [2/4] Applying deployment...
kubectl apply -f "!DEPLOY_FILE!"
if !ERRORLEVEL! neq 0 (
    echo ERROR: Failed to apply deployment.
    exit /b 1
)

echo [3/4] Applying service...
kubectl apply -f "!TEMP_DIR!\service.yaml"
if !ERRORLEVEL! neq 0 (
    echo ERROR: Failed to apply service.
    exit /b 1
)

echo [4/4] Applying ingress...
kubectl apply -f "!TEMP_DIR!\ingress.yaml"
if !ERRORLEVEL! neq 0 (
    echo ERROR: Failed to apply ingress.
    exit /b 1
)

:: -------------------------------------------------------
:: Wait for rollout
:: -------------------------------------------------------
echo.
echo Waiting for deployment rollout...
kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE! --timeout=300s
if !ERRORLEVEL! neq 0 (
    echo WARNING: Rollout did not complete within timeout. Check pod status manually.
)

:: -------------------------------------------------------
:: Verify resources
:: -------------------------------------------------------
echo.
echo Verifying deployed resources...
kubectl get pods,svc,ingress -n !NAMESPACE!

echo.
echo ==============================================
echo   DEPLOYMENT COMPLETE!
echo   Application: !APP_NAME!
echo   Namespace:   !NAMESPACE!
echo   Image:       !IMAGE_URI!
echo   Check URL:   kubectl get ingress -n !NAMESPACE!
echo ==============================================
echo.
echo Rollback command (if needed):
echo   kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!

:: Cleanup temp files
rmdir /s /q "!TEMP_DIR!" >nul 2>&1

endlocal
