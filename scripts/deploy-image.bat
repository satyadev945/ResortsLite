@echo off & setlocal enabledelayedexpansion
rem Deploys the resmo image to AWS EKS with kubectl.
rem Run from the repository root - scripts\deploy-image.bat

set "APP_NAME=resmo"
set "NAMESPACE=resmo"

where aws >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo ERROR the AWS CLI is required but not installed
    exit /b 1
)
where kubectl >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo ERROR kubectl is required but not installed
    exit /b 1
)

rem Keep a copy of the templates with their placeholders, restored at the end
set "TEMPLATE_DIR=%TEMP%\resmo_templates"
if not exist "!TEMPLATE_DIR!" mkdir "!TEMPLATE_DIR!"
copy /y kubernetes\deployment.yaml "!TEMPLATE_DIR!\deployment.yaml" >nul

echo === Deploying !APP_NAME! to AWS EKS ===
set /p AWS_REGION="Enter AWS region (for example us-east-1): "
set /p CLUSTER_NAME="Enter EKS cluster name: "
set /p IMAGE_URI="Enter the image URI (registry/repository and tag): "
if "!AWS_REGION!"=="" (
    echo ERROR region, cluster name and image URI are required
    exit /b 1
)
if "!CLUSTER_NAME!"=="" (
    echo ERROR region, cluster name and image URI are required
    exit /b 1
)
if "!IMAGE_URI!"=="" (
    echo ERROR region, cluster name and image URI are required
    exit /b 1
)

set /p SPRING_DATASOURCE_URL="Enter value for SPRING_DATASOURCE_URL (or press Enter to skip): "
set /p SPRING_DATASOURCE_USERNAME="Enter value for SPRING_DATASOURCE_USERNAME (or press Enter to skip): "
set /p APP_PAYMENT_ENDPOINT="Enter value for APP_PAYMENT_ENDPOINT (or press Enter to skip): "
set /p APP_INVENTORY_ENDPOINT="Enter value for APP_INVENTORY_ENDPOINT (or press Enter to skip): "
set /p APP_NOTIFICATION_ENDPOINT="Enter value for APP_NOTIFICATION_ENDPOINT (or press Enter to skip): "

rem The credential is read without echo through PowerShell
powershell -NoProfile -Command "$s = Read-Host 'Enter value for DB_PASSWORD (credential, not shown)' -AsSecureString; [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))" > "%TEMP%\resmo_dbpw.txt"
set /p DB_PASSWORD=<"%TEMP%\resmo_dbpw.txt"
del "%TEMP%\resmo_dbpw.txt" >nul 2>&1
if "!DB_PASSWORD!"=="" (
    echo ERROR DB_PASSWORD is required
    exit /b 1
)

echo Configuring kubectl for the cluster
aws eks update-kubeconfig --region !AWS_REGION! --name !CLUSTER_NAME!
if !ERRORLEVEL! neq 0 (
    echo ERROR aws eks update-kubeconfig failed
    exit /b 1
)
kubectl cluster-info
if !ERRORLEVEL! neq 0 exit /b 1

echo Applying the namespace and the path ConfigMap
kubectl apply -f kubernetes\namespace.yaml
if !ERRORLEVEL! neq 0 (
    echo ERROR the namespace could not be applied
    exit /b 1
)
kubectl apply -f kubernetes\configmap.yaml
if !ERRORLEVEL! neq 0 (
    echo ERROR the ConfigMap could not be applied
    exit /b 1
)

echo Creating the Secret !APP_NAME!-secrets
kubectl create secret generic !APP_NAME!-secrets -n !NAMESPACE! --from-literal=DB_PASSWORD="!DB_PASSWORD!" --dry-run=client -o yaml | kubectl apply -f -
if !ERRORLEVEL! neq 0 (
    echo ERROR the Secret could not be applied
    exit /b 1
)

echo Filling in the placeholders
powershell -NoProfile -Command "$f = 'kubernetes\deployment.yaml'; $c = Get-Content $f -Raw; $u = $env:SPRING_DATASOURCE_URL; if (-not $u) { $u = 'jdbc:oracle:thin:@db-prod.resorts-internal.com:1521:ORCL' }; $n = $env:SPRING_DATASOURCE_USERNAME; if (-not $n) { $n = 'admin' }; $p = $env:APP_PAYMENT_ENDPOINT; if (-not $p) { $p = 'http://payment-svc.internal:9090/charge' }; $i = $env:APP_INVENTORY_ENDPOINT; if (-not $i) { $i = 'http://inventory-svc.internal:8081/rooms' }; $t = $env:APP_NOTIFICATION_ENDPOINT; if (-not $t) { $t = 'http://notify.internal:7070/send' }; $c = $c.Replace('{{IMAGE_URI}}', $env:IMAGE_URI).Replace('{{NAMESPACE}}', $env:NAMESPACE).Replace('{{SPRING_DATASOURCE_URL}}', $u).Replace('{{SPRING_DATASOURCE_USERNAME}}', $n).Replace('{{APP_PAYMENT_ENDPOINT}}', $p).Replace('{{APP_INVENTORY_ENDPOINT}}', $i).Replace('{{APP_NOTIFICATION_ENDPOINT}}', $t); Set-Content -Path $f -Value $c -NoNewline"
if !ERRORLEVEL! neq 0 (
    echo ERROR the placeholders could not be replaced
    copy /y "!TEMPLATE_DIR!\deployment.yaml" kubernetes\deployment.yaml >nul
    exit /b 1
)

echo Applying the manifests
kubectl apply -f kubernetes\deployment.yaml
if !ERRORLEVEL! neq 0 (
    echo ERROR deployment.yaml could not be applied
    copy /y "!TEMPLATE_DIR!\deployment.yaml" kubernetes\deployment.yaml >nul
    exit /b 1
)
copy /y "!TEMPLATE_DIR!\deployment.yaml" kubernetes\deployment.yaml >nul
kubectl apply -f kubernetes\service.yaml
if !ERRORLEVEL! neq 0 (
    echo ERROR service.yaml could not be applied
    exit /b 1
)
kubectl apply -f kubernetes\ingress.yaml
if !ERRORLEVEL! neq 0 (
    echo ERROR ingress.yaml could not be applied
    exit /b 1
)

echo Waiting for the rollout
kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE! --timeout=600s
if !ERRORLEVEL! neq 0 (
    echo ERROR the rollout did not finish
    echo Rollback with kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
    echo Inspect with kubectl describe pods -n !NAMESPACE!
    exit /b 1
)

kubectl get pods,svc,ingress -n !NAMESPACE!
echo Application URL - the hostname of the ingress below, with the Host header !APP_NAME!.example.com
kubectl get ingress !APP_NAME!-ingress -n !NAMESPACE! -o jsonpath="{.status.loadBalancer.ingress[0].hostname}"
echo.
echo Rollback if needed with kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
endlocal
