# Despliegue de resmo (ResortsLite) en AWS EKS

Aplicación Spring Boot 2.7.18 sobre Java 8, empaquetada con Maven como un jar ejecutable (`spring-boot-maven-plugin`), puerto 8080.
Este documento cubre la ejecución local con Docker Compose, la construcción y publicación de la imagen y el despliegue en Kubernetes (AWS EKS).

## 1. Requisitos previos y del sistema

- Docker 20.10 o superior (con BuildKit) para construir la imagen.
- AWS CLI v2 configurada (`aws configure`) con un usuario o rol IAM con permisos sobre ECR (`ecr:GetAuthorizationToken`, `ecr:CreateRepository`, `ecr:DescribeRepositories`, `ecr:BatchCheckLayerAvailability`, `ecr:InitiateLayerUpload`, `ecr:UploadLayerPart`, `ecr:CompleteLayerUpload`, `ecr:PutImage`) y sobre EKS (`eks:DescribeCluster`, `eks:ListClusters`).
- `kubectl` compatible con la versión del clúster.
- `eksctl` para crear el clúster (opcional si ya existe).
- Una base de datos Oracle accesible desde el clúster (la aplicación no la incluye; se alcanza por variables de entorno).
- Recursos mínimos por pod: 250m de CPU y 512 MiB de memoria (límites: 500m y 1 GiB).
- Windows: PowerShell disponible para los scripts `.bat`.

## 2. Ejecución local con Docker Compose

`docker-compose.yml` define un único servicio, `resmo`. La base de datos y los servicios externos no se incluyen: se alcanzan por variables de entorno.

```bash
export SPRING_DATASOURCE_URL='jdbc:oracle:thin:@<host>:1521:<sid>'
export DB_PASSWORD='<contraseña>'          # obligatoria, nunca se escribe en archivos
# opcionales: SPRING_DATASOURCE_USERNAME, APP_PAYMENT_ENDPOINT, APP_INVENTORY_ENDPOINT, APP_NOTIFICATION_ENDPOINT
docker compose up --build
```

La aplicación queda en `http://localhost:8080`; la salud en `http://localhost:8080/actuator/health`.
Los volúmenes `resmo-reports` y `resmo-backups` conservan los informes y las copias (`/app/reports`, `/app/backups`).

## 3. Construcción y publicación de la imagen

Desde la raíz del repositorio:

```bash
./scripts/build-push.sh        # Linux / macOS
scripts\build-push.bat         # Windows
```

El script pregunta el registro (1. AWS ECR, 2. Docker Hub), sus datos y el `IMAGE_TAG` (vacío = `latest`), construye con `docker build -f Dockerfile -t <registro>/<repo>:<tag> .`, inicia sesión (en ECR con `aws ecr get-login-password`, creando el repositorio si no existe) y publica. Al final muestra la URI completa de la imagen, que necesita el script de despliegue.

## 4. Despliegue en AWS EKS

### 4.1 Clúster y kubectl

```bash
eksctl create cluster --name resmo-cluster --region us-east-1 --nodes 2 --node-type t3.medium
aws eks update-kubeconfig --region us-east-1 --name resmo-cluster
kubectl cluster-info
```

El Ingress usa el AWS Load Balancer Controller (`kubernetes.io/ingress.class: alb`); debe estar instalado en el clúster (Helm, chart `eks/aws-load-balancer-controller`, con su rol IAM/IRSA). Los nodos deben poder descargar la imagen de ECR (política `AmazonEC2ContainerRegistryReadOnly`).

### 4.2 Despliegue con el script

```bash
./scripts/deploy-image.sh      # Linux / macOS
scripts\deploy-image.bat       # Windows
```

El script pide región, nombre del clúster y URI de la imagen; pide cada variable (`Enter value for <variable> (or press Enter to skip)`; si se omite se mantiene el valor que ya traía la configuración de la aplicación) y la credencial `DB_PASSWORD` sin eco. Después configura kubectl, aplica `namespace.yaml` y `configmap.yaml`, crea el Secret `resmo-secrets`, sustituye los marcadores `"{{...}}"` de `deployment.yaml` con `sed`, aplica deployment, service e ingress, espera el rollout y muestra pods, servicios, ingress y la URL. Al terminar restaura las plantillas con sus marcadores.

### 4.3 Los manifiestos (`kubernetes/`)

- `namespace.yaml`: Namespace `resmo` con la etiqueta `name: resmo`.
- `configmap.yaml`: ConfigMap `resmo-path-config` con `REPORT_PATH=/app/reports` y `BACKUP_PATH=/app/backups` (las rutas que antes estaban fijas en el código).
- `deployment.yaml`: Deployment `resmo`, 2 réplicas, contenedor `resmo` con `image: "{{IMAGE_URI}}"`, puerto 8080, variables `SPRING_DATASOURCE_URL`, `SPRING_DATASOURCE_USERNAME`, `APP_*_ENDPOINT` como marcadores, `DB_PASSWORD` desde el Secret `resmo-secrets` (clave `DB_PASSWORD`), volúmenes `emptyDir` en `/app/reports` y `/app/backups`, recursos (requests 250m/512Mi, limits 500m/1Gi) y sondas `liveness` (`/actuator/health/liveness`) y `readiness` (`/actuator/health/readiness`).
- `service.yaml`: Service `resmo-service`, ClusterIP, puerto 80 a 8080.
- `ingress.yaml`: Ingress `resmo-ingress`, host `resmo.example.com`, ruta `/` hacia `resmo-service:80`, con anotaciones del ALB (`scheme: internet-facing`, `target-type: ip`, ruta de salud `/actuator/health/readiness`).

Los informes y copias en `emptyDir` se pierden al reemplazar el pod. Para conservarlos, monte un volumen persistente (EBS/EFS) en esas rutas o use S3.

### 4.4 Reversión

```bash
kubectl rollout undo deployment/resmo -n resmo
kubectl rollout history deployment/resmo -n resmo
```

## 5. Configuración y variables de entorno

| Variable | Uso | Origen |
|---|---|---|
| `SPRING_DATASOURCE_URL` | URL JDBC de Oracle (`spring.datasource.url`) | marcador en deployment |
| `SPRING_DATASOURCE_USERNAME` | usuario de la base de datos | marcador en deployment |
| `DB_PASSWORD` | contraseña (`spring.datasource.password=${DB_PASSWORD}`) | Secret `resmo-secrets` |
| `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT`, `APP_NOTIFICATION_ENDPOINT` | servicios externos (`app.*.endpoint`) | marcadores |
| `REPORT_PATH` | directorio de informes (por defecto `/app/reports`) | ConfigMap |
| `BACKUP_PATH` | directorio de copias (por defecto `/app/backups`) | ConfigMap |
| `SPRING_PROFILES_ACTIVE` | perfil de Spring (`prod` en la imagen) | Dockerfile |
| `JAVA_OPTS` | opciones de la JVM | Dockerfile |

## 6. Seguridad y buenas prácticas

- La contraseña de la base de datos ya no está en `application.properties`: se resuelve desde `DB_PASSWORD`, que viene de un Secret. No la guarde en ConfigMaps, imágenes ni repositorios. La contraseña anterior estuvo en el historial del repositorio: rótela.
- Considere AWS Secrets Manager con el External Secrets Operator o el CSI driver y cifrado de Secrets con KMS.
- El contenedor se ejecuta como usuario no root (`app`).
- `pom.xml` mantiene `log4j-core 2.14.1` (Log4Shell, CVE-2021-44228) y `commons-collections 3.2.1` (CVE-2015-6420): no formaban parte de los bloqueadores y no se tocaron; actualícelos antes de producción.
- Algunas URL de servicios internos siguen siendo HTTP (`BookingController`, `ReportService`); use HTTPS en producción.
- Use ECR con escaneo de imágenes, políticas de red y límites de recursos.

## 7. Resolución de problemas

- Pods (`CrashLoopBackOff`, `ImagePullBackOff`): `kubectl describe pod -n resmo <pod>` y `kubectl logs -n resmo <pod>`. `ImagePullBackOff`: revise la URI y los permisos de ECR del rol de los nodos. Arranque fallido con `Could not resolve placeholder 'DB_PASSWORD'`: falta el Secret `resmo-secrets` (`kubectl get secret resmo-secrets -n resmo`). Errores de conexión Oracle: revise `SPRING_DATASOURCE_URL`, grupos de seguridad y VPC.
- Sondas fallando: la aplicación tarda en arrancar; aumente `initialDelaySeconds`. Compruebe `kubectl port-forward -n resmo deploy/resmo 8080:8080` y `curl localhost:8080/actuator/health`.
- Servicio: `kubectl get endpoints resmo-service -n resmo` debe listar los pods; si está vacío, revise las etiquetas `app: resmo` y que los pods estén `Ready`.
- Ingress: `kubectl describe ingress resmo-ingress -n resmo`; sin dirección, revise que el AWS Load Balancer Controller esté en ejecución (`kubectl logs -n kube-system deployment/aws-load-balancer-controller`), las subredes etiquetadas para ELB y el DNS del host `resmo.example.com`.
- Rutas de archivos: `kubectl exec -n resmo deploy/resmo -- ls -ld /app/reports /app/backups`.

## 8. Escalado y gestión

```bash
kubectl scale deployment/resmo -n resmo --replicas=4
kubectl autoscale deployment resmo -n resmo --cpu-percent=70 --min=2 --max=6   # HPA (requiere metrics-server)
kubectl set image deployment/resmo resmo=<nueva-uri> -n resmo                  # actualización gradual (rolling update)
kubectl rollout status deployment/resmo -n resmo
kubectl rollout undo deployment/resmo -n resmo
```

Para ampliar el clúster: `eksctl scale nodegroup --cluster resmo-cluster --name <grupo> --nodes 3`, o use Cluster Autoscaler/Karpenter.

## 9. Notas de Java

- Imagen de construcción `maven:3.8.6-openjdk-8-slim`; imagen de ejecución `eclipse-temurin:8-jdk`. El jar es ejecutable (repackage de Spring Boot) y se inicia con `java -jar app.jar`; `exec` hace que java reciba SIGTERM para un apagado ordenado.
- `JAVA_OPTS` por defecto: `-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8 -Duser.timezone=UTC`. `-Xmx512m` fija el máximo del heap; con el límite de 1 GiB quedan unos 512 MiB para metaspace, hilos y memoria nativa. Si sube el límite del pod, suba `-Xmx` (o quite `-Xmx` y confíe en `MaxRAMPercentage=75.0`). El heap más memoria no-heap debe caber siempre en el límite, o Kubernetes terminará el pod por OOM.
- `TZ=UTC`, `LANG=C.UTF-8`.
- Perfiles: la imagen define `SPRING_PROFILES_ACTIVE=prod` (no hay archivos `application-*.properties`; cambie la variable para otro perfil). Registro con `LOGGING_LEVEL_ROOT=INFO` en la salida estándar.
- Salud: se añadió `spring-boot-starter-actuator`; se exponen `/actuator/health`, `/actuator/health/liveness` y `/actuator/health/readiness` en el puerto 8080 (`management.endpoints.web.exposure.include=health`, `management.endpoint.health.probes.enabled=true`). Kubernetes usa liveness y readiness; el ALB usa readiness. Estas sondas no dependen de la base de datos, por lo que una caída de Oracle no reinicia los pods.
- La imagen no define `HEALTHCHECK`: la plataforma comprueba el endpoint de salud.
- Nota: el `application.properties` conserva `spring.jpa.hibernate.ddl-auto=update` y Oracle como base de datos; `h2` está en el classpath en runtime pero no se usa mientras `spring.datasource.url` apunte a Oracle.
