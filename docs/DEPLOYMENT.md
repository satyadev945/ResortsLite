# Despliegue de mup-orce en AWS EKS

Aplicacion Spring Boot 2.7.18 (Java 8, Maven) que expone una API REST de reservas en el puerto 8080. Este documento cubre el uso local con Docker Compose, la publicacion de la imagen en AWS ECR o Docker Hub y el despliegue en Amazon EKS.

## 1. Requisitos previos y del sistema

- Docker 20.10 o superior (con BuildKit) para construir la imagen.
- Docker Compose v2 para el uso local.
- AWS CLI v2 configurada (`aws configure` o SSO) con permisos suficientes.
- kubectl compatible con la version del cluster EKS.
- eksctl para crear el cluster (opcional si ya existe uno).
- Permisos IAM: `ecr:GetAuthorizationToken`, `ecr:CreateRepository`, `ecr:DescribeRepositories`, `ecr:BatchCheckLayerAvailability`, `ecr:InitiateLayerUpload`, `ecr:UploadLayerPart`, `ecr:CompleteLayerUpload`, `ecr:PutImage`, `eks:DescribeCluster`, `eks:ListClusters`, y el acceso al cluster concedido en el ConfigMap `aws-auth` o con EKS access entries.
- Una base de datos Oracle accesible desde el cluster (externa; este proyecto no la crea).
- Recursos minimos por pod: 250m de CPU y 512Mi de memoria (limites 500m y 1Gi).
- Para el Ingress, el AWS Load Balancer Controller instalado en el cluster.

## 2. Configuracion y variables de entorno

La aplicacion lee su configuracion de `application.properties`; Spring Boot permite sobrescribir cada propiedad con variables de entorno.

- `DB_PASSWORD` (credencial, obligatoria): contrasena de la base de datos, leida por `spring.datasource.password=${DB_PASSWORD}`. En Kubernetes viene del Secret `mup-orce-secrets` (clave `DB_PASSWORD`).
- `SPRING_DATASOURCE_URL`: URL JDBC de Oracle (por ejemplo `jdbc:oracle:thin:@host:1521:ORCL`).
- `SPRING_DATASOURCE_USERNAME`: usuario de la base de datos.
- `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT`, `APP_NOTIFICATION_ENDPOINT`: servicios externos (propiedades `app.payment.endpoint`, `app.inventory.endpoint`, `app.notification.endpoint`).
- `REPORT_PATH` (por defecto `/app/reports`): directorio de informes; sustituye a la ruta absoluta que estaba escrita en el codigo (`/var/legacy/reports/`). Lo leen `ReportService` y `BookingController`.
- `BACKUP_PATH` (por defecto `/app/backups`): directorio de copias; sustituye a `C:\ResortBackups\nightly\`.
- `SPRING_PROFILES_ACTIVE`: perfil de Spring (por defecto `prod` en la imagen).
- `JAVA_OPTS`: opciones de la JVM.

Nunca escriba contrasenas en ficheros versionados ni en la imagen. En Kubernetes use el Secret creado por `scripts/deploy-image.sh`; para mayor seguridad puede usar AWS Secrets Manager con el CSI driver.

## 3. Puesta en marcha local con Docker Compose

```bash
export SPRING_DATASOURCE_URL='jdbc:oracle:thin:@host:1521:ORCL'
export SPRING_DATASOURCE_USERNAME='usuario'
export DB_PASSWORD='contrasena'
docker compose up --build
```

Compose define un unico servicio, `mup-orce`, con el puerto 8080 y volumenes para `/app/reports` y `/app/backups`. No incluye base de datos: se accede a la externa mediante las variables anteriores. Compruebe el estado en `http://localhost:8080/actuator/health`.

## 4. Construir y publicar la imagen

Desde la raiz del repositorio:

```bash
./scripts/build-push.sh        # Linux y macOS
scripts\build-push.bat         # Windows
```

El script pregunta el registro (1. AWS ECR, 2. Docker Hub), sus datos y el `IMAGE_TAG` (vacio equivale a `latest`), construye con `docker build -f Dockerfile -t <registro>/<repo>:<tag> .`, inicia sesion y sube la imagen. En ECR crea el repositorio si no existe. Al final muestra la URI completa que debe usar en el despliegue.

## 5. Despliegue en AWS EKS

### 5.1 Cluster y kubectl

Si no hay cluster:

```bash
eksctl create cluster --name mup-orce-cluster --region us-east-1 --nodes 2 --node-type t3.medium
```

Instale el AWS Load Balancer Controller siguiendo la documentacion de AWS (requiere un proveedor OIDC y una politica IAM). Configure kubectl:

```bash
aws eks update-kubeconfig --region <region> --name <cluster>
kubectl cluster-info
```

### 5.2 Ejecutar el despliegue

```bash
./scripts/deploy-image.sh      # Linux y macOS
scripts\deploy-image.bat       # Windows
```

El script pide region, cluster, URI de la imagen y cada variable de entorno (`Enter value for <variable> (or press Enter to skip)`), y la contrasena `DB_PASSWORD` sin eco. Despues configura kubectl, aplica `namespace.yaml`, crea el Secret `mup-orce-secrets`, sustituye los marcadores `{{...}}` de `deployment.yaml` (restaurando el fichero original al terminar), aplica deployment, service e ingress, espera el rollout y muestra pods, servicio, ingress y la URL.

### 5.3 Los manifiestos

- `kubernetes/namespace.yaml`: namespace `mup-orce` con la etiqueta `name: mup-orce`.
- `kubernetes/deployment.yaml`: Deployment `mup-orce` con 2 replicas, contenedor con la imagen `{{IMAGE_URI}}`, puerto 8080, variables de entorno, `DB_PASSWORD` desde el Secret `mup-orce-secrets`, recursos (requests 250m/512Mi, limits 500m/1Gi), volumenes `emptyDir` para `/app/reports` y `/app/backups` y sondas HTTP sobre Actuator.
- `kubernetes/service.yaml`: Service `mup-orce-service`, ClusterIP, puerto 80 hacia 8080.
- `kubernetes/ingress.yaml`: Ingress `mup-orce-ingress` con las anotaciones del AWS Load Balancer Controller (`kubernetes.io/ingress.class: alb`, `alb.ingress.kubernetes.io/scheme: internet-facing`) para el host `mup-orce.example.com`. Cambie el host por su dominio real.

Los informes y copias en `emptyDir` se pierden al reiniciar el pod; para conservarlos use un PersistentVolumeClaim (EBS o EFS) montado en las mismas rutas.

## 6. Seguridad y buenas practicas

- El contenedor se ejecuta como usuario no root (uid 1001).
- Las credenciales van en un Secret de Kubernetes, nunca en la imagen, el compose o los manifiestos. Considere AWS Secrets Manager y cifrado de secrets con KMS.
- Se han eliminado las contrasenas en texto plano de `application.properties`. Rote la contrasena anterior de la base de datos, porque estuvo en el repositorio.
- Restrinja con security groups el acceso a la base de datos solo a los nodos del cluster.
- El pom declara dependencias con vulnerabilidades conocidas (log4j-core 2.14.1, commons-collections 3.2.1); no se han modificado porque no son parte de este trabajo, pero deben actualizarse antes de produccion.
- Use HTTPS en el ALB (anotaciones `alb.ingress.kubernetes.io/certificate-arn` y `listen-ports`).
- Las sesiones HTTP y la cache en memoria son locales a cada pod; con 2 replicas el estado no se comparte.
- Los endpoints Actuator expuestos por defecto son solo `health`.

## 7. Notas de Java

- Imagen de ejecucion `eclipse-temurin:8-jre`; compilacion con `maven:3.8.6-openjdk-8-slim`.
- `JAVA_OPTS` por defecto: `-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0`. Con un limite de 1Gi, el heap maximo de 512m deja margen para metaspace, hilos y memoria nativa. Si sube el limite de memoria, suba `-Xmx` (o quite `-Xmx` y deje que `MaxRAMPercentage` calcule el heap). Si ambos estan presentes, `-Xmx` prevalece. `TZ=UTC`, `LANG=C.UTF-8`.
- `ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]`: `java` es el proceso principal y recibe SIGTERM para un apagado ordenado.
- Perfiles de Spring: `SPRING_PROFILES_ACTIVE` (por defecto `prod`; el proyecto no define ficheros por perfil).
- Salud: se anadio `spring-boot-starter-actuator` y `management.endpoint.health.probes.enabled=true`. Las sondas usan `/actuator/health/liveness` (liveness) y `/actuator/health/readiness` (readiness); `/actuator/health` da el estado completo, que incluye la base de datos. El ALB comprueba `/actuator/health/readiness`.
- La aplicacion necesita la base de datos Oracle al arrancar (JPA con `ddl-auto=update`); sin ella el pod no llega a estar listo.

## 8. Solucion de problemas

### Pods
- `kubectl get pods -n mup-orce` y `kubectl describe pod <pod> -n mup-orce`.
- `ImagePullBackOff`: revise la URI de la imagen y que los nodos tengan permiso de lectura en ECR (politica `AmazonEC2ContainerRegistryReadOnly`).
- `CrashLoopBackOff`: `kubectl logs <pod> -n mup-orce`; suele ser una URL, usuario o contrasena de base de datos incorrectos, o el error `Could not resolve placeholder 'DB_PASSWORD'` si falta el Secret.
- `OOMKilled`: aumente el limite de memoria y ajuste `-Xmx`.
- Sondas fallando: aumente `initialDelaySeconds` si el arranque es lento.

### Servicio
- `kubectl get endpoints mup-orce-service -n mup-orce` debe listar las IP de los pods; si esta vacio, el selector `app: mup-orce` o la sonda de readiness fallan.
- Prueba directa: `kubectl port-forward svc/mup-orce-service 8080:80 -n mup-orce`.

### Ingress
- `kubectl describe ingress mup-orce-ingress -n mup-orce`; si no aparece ADDRESS, revise los logs del AWS Load Balancer Controller (`kubectl logs -n kube-system deployment/aws-load-balancer-controller`), las etiquetas de las subredes y los permisos IAM.
- El host `mup-orce.example.com` debe resolverse (registro CNAME hacia el ALB).

### EKS
- `error: You must be logged in to the server`: revise la identidad (`aws sts get-caller-identity`) y el acceso al cluster.
- Nodos sin capacidad: `kubectl describe nodes` y escale el grupo de nodos.

## 9. Escalado y gestion

- Manual: `kubectl scale deployment/mup-orce --replicas=4 -n mup-orce`.
- HPA (requiere metrics-server): `kubectl autoscale deployment mup-orce --cpu-percent=70 --min=2 --max=6 -n mup-orce`.
- Actualizaciones continuas: `kubectl set image deployment/mup-orce mup-orce=<nueva-imagen> -n mup-orce` y `kubectl rollout status deployment/mup-orce -n mup-orce`.
- Rollback: `kubectl rollout undo deployment/mup-orce -n mup-orce`; historial con `kubectl rollout history deployment/mup-orce -n mup-orce`.
- Nodos: `eksctl scale nodegroup --cluster <cluster> --name <nodegroup> --nodes 3`.
- Limpieza: `kubectl delete namespace mup-orce`.
