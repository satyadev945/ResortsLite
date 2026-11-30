@echo off
setlocal enabledelayedexpansion
rem Deploys the pushed image to a GKE cluster with kubectl.
rem Run from the repository root, scripts\deploy-image.bat

set "APP_NAME=mono-jav-mqqsl-db-er3"
set "NAMESPACE=mono-jav-mqqsl-db-er3"

echo === Deploying !APP_NAME! to GCP GKE ===

where gcloud >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo gcloud is required but not installed
    exit /b 1
)
where kubectl >nul 2>&1
if !ERRORLEVEL! neq 0 (
    echo kubectl is required but not installed
    exit /b 1
)
if not exist kubernetes\deployment.yaml (
    echo kubernetes\deployment.yaml not found. Run this script from the repository root
    exit /b 1
)

set /p GCP_PROJECT="Enter the GCP project ID "
set /p GCP_ZONE="Enter the GCP zone, for example us-central1-a "
set /p CLUSTER_NAME="Enter the GKE cluster name "
set /p IMAGE_URI="Enter the image URI, the registry path with the tag "
if "!GCP_PROJECT!"=="" (
    echo The project ID is required
    exit /b 1
)
if "!GCP_ZONE!"=="" (
    echo The zone is required
    exit /b 1
)
if "!CLUSTER_NAME!"=="" (
    echo The cluster name is required
    exit /b 1
)
if "!IMAGE_URI!"=="" (
    echo The image URI is required
    exit /b 1
)

set /p SPRING_DATASOURCE_URL="Enter value for SPRING_DATASOURCE_URL (or press Enter to skip) "
set /p REDIS_HOST="Enter value for REDIS_HOST, required "
set /p REDIS_PORT="Enter value for REDIS_PORT (or press Enter to skip, default 6379) "
set /p PAYMENT_API_URL="Enter value for PAYMENT_API_URL (or press Enter to skip) "
if "!REDIS_HOST!"=="" (
    echo REDIS_HOST is required
    exit /b 1
)
if "!REDIS_PORT!"=="" set "REDIS_PORT=6379"

rem The credentials are read with PowerShell so they are not echoed
set "TMP_OUT=%TEMP%\deploy-image-input.txt"
powershell -NoProfile -Command "$s = Read-Host 'Enter value for DB_USERNAME (hidden)' -AsSecureString; [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))" > "!TMP_OUT!"
set /p DB_USERNAME=<"!TMP_OUT!"
powershell -NoProfile -Command "$s = Read-Host 'Enter value for DB_PASSWORD (hidden)' -AsSecureString; [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))" > "!TMP_OUT!"
set /p DB_PASSWORD=<"!TMP_OUT!"
powershell -NoProfile -Command "$s = Read-Host 'Enter value for REDIS_AUTH_TOKEN (hidden, press Enter if there is no AUTH)' -AsSecureString; [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))" > "!TMP_OUT!"
set "REDIS_AUTH_TOKEN="
set /p REDIS_AUTH_TOKEN=<"!TMP_OUT!"
del "!TMP_OUT!" 2>nul
if "!DB_USERNAME!"=="" (
    echo DB_USERNAME is required
    exit /b 1
)
if "!DB_PASSWORD!"=="" (
    echo DB_PASSWORD is required
    exit /b 1
)

echo Configuring kubectl for the cluster !CLUSTER_NAME!
gcloud container clusters get-credentials !CLUSTER_NAME! --zone !GCP_ZONE! --project !GCP_PROJECT!
if !ERRORLEVEL! neq 0 (
    echo Could not get the credentials of the cluster. Check gcloud auth login, the project, the zone and the cluster name
    exit /b 1
)
kubectl cluster-info
if !ERRORLEVEL! neq 0 (
    echo kubectl cannot reach the cluster
    exit /b 1
)

rem Keep the template, it is restored at the end
copy /y kubernetes\deployment.yaml kubernetes\deployment.yaml.orig >nul

echo Applying the namespace
kubectl apply -f kubernetes/namespace.yaml
if !ERRORLEVEL! neq 0 (
    echo Applying namespace.yaml failed
    goto :failed
)

echo Creating the secret !APP_NAME!-secrets
kubectl create secret generic !APP_NAME!-secrets -n !NAMESPACE! --from-literal=DB_USERNAME="!DB_USERNAME!" --from-literal=DB_PASSWORD="!DB_PASSWORD!" --from-literal=REDIS_AUTH_TOKEN="!REDIS_AUTH_TOKEN!" --dry-run=client -o yaml > "%TEMP%\deploy-image-secret.yaml"
if !ERRORLEVEL! neq 0 (
    echo Creating the secret failed
    goto :failed
)
kubectl apply -f "%TEMP%\deploy-image-secret.yaml"
set "SECRET_STATUS=!ERRORLEVEL!"
del "%TEMP%\deploy-image-secret.yaml" 2>nul
if !SECRET_STATUS! neq 0 (
    echo Applying the secret failed
    goto :failed
)

echo Filling in the placeholders
set "PS_EDIT=$f='kubernetes/deployment.yaml'; $t=Get-Content -Raw $f; $t=$t.Replace('{{IMAGE_URI}}',$env:IMAGE_URI).Replace('{{NAMESPACE}}',$env:NAMESPACE).Replace('{{REDIS_HOST}}',$env:REDIS_HOST).Replace('{{REDIS_PORT}}',$env:REDIS_PORT);"
if "!SPRING_DATASOURCE_URL!"=="" (
    set "PS_EDIT=!PS_EDIT! $t=[regex]::Replace($t,'(?m)^\s*- name: SPRING_DATASOURCE_URL\r?\n.*\r?\n','');"
) else (
    set "PS_EDIT=!PS_EDIT! $t=$t.Replace('{{SPRING_DATASOURCE_URL}}',$env:SPRING_DATASOURCE_URL);"
)
if "!PAYMENT_API_URL!"=="" (
    set "PS_EDIT=!PS_EDIT! $t=[regex]::Replace($t,'(?m)^\s*- name: PAYMENT_API_URL\r?\n.*\r?\n','');"
) else (
    set "PS_EDIT=!PS_EDIT! $t=$t.Replace('{{PAYMENT_API_URL}}',$env:PAYMENT_API_URL);"
)
set "PS_EDIT=!PS_EDIT! Set-Content -NoNewline -Path $f -Value $t"
powershell -NoProfile -Command "!PS_EDIT!"
if !ERRORLEVEL! neq 0 (
    echo Filling in the placeholders failed
    goto :failed
)

echo Applying the deployment, the service and the ingress
kubectl apply -f kubernetes/deployment.yaml
if !ERRORLEVEL! neq 0 (
    echo Applying deployment.yaml failed
    goto :failed
)
kubectl apply -f kubernetes/service.yaml
if !ERRORLEVEL! neq 0 (
    echo Applying service.yaml failed
    goto :failed
)
kubectl apply -f kubernetes/ingress.yaml
if !ERRORLEVEL! neq 0 (
    echo Applying ingress.yaml failed
    goto :failed
)

echo Waiting for the rollout
kubectl rollout status deployment/!APP_NAME! -n !NAMESPACE! --timeout=300s
if !ERRORLEVEL! neq 0 (
    echo The rollout failed. To go back to the previous version run
    echo   kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!
    echo To look into it run kubectl describe pods -n !NAMESPACE!
    goto :failed
)

kubectl get pods,svc,ingress -n !NAMESPACE!
echo The application URL is the address of the ingress, host !APP_NAME!.example.com
kubectl get ingress !APP_NAME!-ingress -n !NAMESPACE! -o jsonpath="{.status.loadBalancer.ingress[0].ip}"
echo.
echo Rollback if needed, kubectl rollout undo deployment/!APP_NAME! -n !NAMESPACE!

copy /y kubernetes\deployment.yaml.orig kubernetes\deployment.yaml >nul
del kubernetes\deployment.yaml.orig 2>nul
echo Deployment finished
endlocal
exit /b 0

:failed
if exist kubernetes\deployment.yaml.orig (
    copy /y kubernetes\deployment.yaml.orig kubernetes\deployment.yaml >nul
    del kubernetes\deployment.yaml.orig 2>nul
)
echo Deployment failed
endlocal
exit /b 1
