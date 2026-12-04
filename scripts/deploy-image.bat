@echo off
setlocal enabledelayedexpansion

REM deploy-image.bat - Deploy the ResortsLite container image to AWS EKS
REM Usage: scripts\deploy-image.bat

echo === ResortsLite Deploy to AWS EKS ===

REM --- Ask for AWS region ---
set /p AWS_REGION="Enter AWS region (e.g. us-east-1): "

REM --- Ask for EKS cluster name ---
set /p CLUSTER_NAME="Enter EKS cluster name: "

REM --- Ask for image URI ---
set /p IMAGE_URI="Enter full image URI (e.g. 123456789012.dkr.ecr.us-east-1.amazonaws.com/resortslite:latest): "

REM --- Ask for environment variables ---
set /p DB_HOST="Enter DB_HOST (or press Enter to skip): "
set /p DB_PORT="Enter DB_PORT (default 1433, or press Enter to skip): "
if "!DB_PORT!"=="" set DB_PORT=1433
set /p DB_NAME="Enter DB_NAME (default ResortsDB, or press Enter to skip): "
if "!DB_NAME!"=="" set DB_NAME=ResortsDB
set /p DB_USERNAME="Enter DB_USERNAME (or press Enter to skip): "
call :read_password DB_PASSWORD "Enter DB_PASSWORD (or press Enter to skip): "
set /p PAYMENT_ENDPOINT="Enter PAYMENT_ENDPOINT (or press Enter to skip): "
set /p INVENTORY_ENDPOINT="Enter INVENTORY_ENDPOINT (or press Enter to skip): "
set /p NOTIFICATION_ENDPOINT="Enter NOTIFICATION_ENDPOINT (or press Enter to skip): "

REM --- Derive project name ---
set PROJECT_NAME=ResortsLite
for /f "delims=" %%i in ('powershell -command "$p = '%PROJECT_NAME%'; ($p.ToLower() -creplace '[^a-z0-9]', '-') -creplace '^-+|-+$','''") do set NAME=%%i

REM --- Configure kubectl for EKS ---
echo Configuring kubectl for EKS cluster: !CLUSTER_NAME!
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (
    echo Failed to configure kubectl for EKS
    exit /b 1
)

REM --- Check cluster connectivity ---
echo Checking cluster connectivity...
kubectl cluster-info
if !ERRORLEVEL! neq 0 (
    echo Cluster connectivity check failed
    exit /b 1
)

REM --- Apply namespace ---
echo Applying namespace...
kubectl apply -f kubernetes/namespace.yaml
if !ERRORLEVEL! neq 0 (
    echo Namespace apply failed
    exit /b 1
)

REM --- Create Kubernetes Secret for credentials ---
echo Creating Kubernetes Secret for credentials...
kubectl create secret generic !NAME!-secrets -n !NAME! --from-literal=db-username="!DB_USERNAME!" --from-literal=db-password="!DB_PASSWORD!" --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (
    echo Secret creation failed
    exit /b 1
)

REM --- Replace placeholders in deployment.yaml ---
echo Replacing placeholders in deployment.yaml...
powershell -Command "(gc kubernetes/deployment.yaml) -replace '{{IMAGE_URI}}', '!IMAGE_URI!' | Out-File -encoding ASCII kubernetes/deployment.yaml"
powershell -Command "(gc kubernetes/deployment.yaml) -replace '{{NAMESPACE}}', '!NAME!' | Out-File -encoding ASCII kubernetes/deployment.yaml"
powershell -Command "(gc kubernetes/deployment.yaml) -replace '{{DB_HOST}}', '!DB_HOST!' | Out-File -encoding ASCII kubernetes/deployment.yaml"
powershell -Command "(gc kubernetes/deployment.yaml) -replace '{{DB_PORT}}', '!DB_PORT!' | Out-File -encoding ASCII kubernetes/deployment.yaml"
powershell -Command "(gc kubernetes/deployment.yaml) -replace '{{DB_NAME}}', '!DB_NAME!' | Out-File -encoding ASCII kubernetes/deployment.yaml"
powershell -Command "(gc kubernetes/deployment.yaml) -replace '{{PAYMENT_ENDPOINT}}', '!PAYMENT_ENDPOINT!' | Out-File -encoding ASCII kubernetes/deployment.yaml"
powershell -Command "(gc kubernetes/deployment.yaml) -replace '{{INVENTORY_ENDPOINT}}', '!INVENTORY_ENDPOINT!' | Out-File -encoding ASCII kubernetes/deployment.yaml"
powershell -Command "(gc kubernetes/deployment.yaml) -replace '{{NOTIFICATION_ENDPOINT}}', '!NOTIFICATION_ENDPOINT!' | Out-File -encoding ASCII kubernetes/deployment.yaml"

REM --- Apply deployment ---
echo Applying deployment...
kubectl apply -f kubernetes/deployment.yaml
if !ERRORLEVEL! neq 0 (
    echo Deployment apply failed
    exit /b 1
)

REM --- Apply service ---
echo Applying service...
kubectl apply -f kubernetes/service.yaml
if !ERRORLEVEL! neq 0 (
    echo Service apply failed
    exit /b 1
)

REM --- Apply ingress ---
echo Applying ingress...
kubectl apply -f kubernetes/ingress.yaml
if !ERRORLEVEL! neq 0 (
    echo Ingress apply failed
    exit /b 1
)

REM --- Wait for rollout ---
echo Waiting for deployment rollout...
kubectl rollout status deployment/!NAME! -n !NAME!
if !ERRORLEVEL! neq 0 (
    echo Rollout failed
    exit /b 1
)

REM --- Show pods, services, and ingress ---
echo === Pods ===
kubectl get pods -n !NAME!
echo === Services ===
kubectl get svc -n !NAME!
echo === Ingress ===
kubectl get ingress -n !NAME!

REM --- Show application URL ---
echo === Application URL ===
kubectl get ingress !NAME!-ingress -n !NAME! -o jsonpath="{.status.loadBalancer.ingress[0].hostname}"

echo.
echo === Deployment complete ===
echo To rollback: kubectl rollout undo deployment/!NAME! -n !NAME!

goto :eof

:read_password
set /p %1=%~2
goto :eof
