# Mono-orc2 - Guia de despliegue en AWS EKS

Aplicacion Spring Boot 2.7.18 (Java 8, Maven) de reservas de resort ("ResortsLite"). Esta guia cubre la ejecucion local con Docker Compose, la construccion y publicacion de la imagen en ECR o Docker Hub, y el despliegue en AWS EKS con kubectl.

## 1. Prerrequisitos y requisitos del sistema

- Docker 20.10 o superior (para construir y probar la imagen).
- AWS CLI v2 configurado (`aws configure`) con permisos IAM para ECR (`ecr:GetAuthorizationToken`, `ecr:CreateRepository`, `ecr:BatchCheckLayerAvailability`, `ecr:PutImage`, `ecr:InitiateLayerUpload`, `ecr:UploadLayerPart`, `ecr:CompleteLayerUpload`) y EKS (`eks:DescribeCluster`).
- kubectl compatible con la version del cluster.
- eksctl, para crear el cluster.
- Un cluster EKS con el AWS Load Balancer Controller instalado (necesario para el Ingress `alb`).
- Una base de datos Oracle accesible desde el cluster. No forma parte de este proyecto: la aplicacion la alcanza por variables de entorno.
- Recursos por pod: 250m CPU / 512Mi de memoria (requests), 500m CPU / 1Gi (limits).

## 2. Ejecucion local con Docker Compose

`docker-compose.yml` define un unico servicio, `mono-orc2`, sin base de datos. Las variables obligatorias se toman del shell que ejecuta compose:

```bash
export SPRING_DATASOURCE_URL='jdbc:oracle:thin:@HOST:1521:ORCL'
export SPRING_DATASOURCE_USERNAME='usuario'
export DB_PASSWORD='la-contrasena'
docker compose up --build
```

La aplicacion queda en http://localhost:8080 y la salud en http://localhost:8080/actuator/health. Los volumenes `mono-orc2-reports`, `mono-orc2-backups` y `mono-orc2-logs` guardan los informes, respaldos y logs.

## 3. Construir y publicar la imagen

Desde la raiz del repositorio:

```bash
./scripts/build-push.sh        # Linux / macOS
scripts\build-push.bat         :: Windows
```

Los scripts piden el registro (1. AWS ECR, 2. Docker Hub), sus datos y el `IMAGE_TAG` (vacio es `latest`), construyen con `docker build -f Dockerfile -t <registro>/<repo>:<tag> .`, inician sesion y suben la imagen. Con ECR inician sesion con `aws ecr get-login-password` y crean el repositorio si no existe.

## 4. Despliegue en AWS EKS

### 4.1 Cluster y kubectl

```bash
eksctl create cluster --name mi-cluster --region us-east-1 --nodes 2
aws eks update-kubeconfig --region us-east-1 --name mi-cluster
kubectl cluster-info
```

Instale el AWS Load Balancer Controller (Helm) segun la documentacion de AWS: es el que crea el ALB del Ingress.

### 4.2 Despliegue con el script

```bash
./scripts/deploy-image.sh      # Linux / macOS
scripts\deploy-image.bat       :: Windows
```

El script pide region, nombre del cluster, URI de la imagen, cada variable de entorno (Enter usa el valor por defecto de la configuracion) y `DB_PASSWORD` sin eco. Luego configura kubectl, aplica `namespace.yaml`, crea el Secret `mono-orc2-secrets`, sustituye los marcadores `{{...}}` de `deployment.yaml` (restaurandolo al terminar), aplica deployment, service e ingress, espera con `kubectl rollout status deployment/mono-orc2 -n mono-orc2` y muestra pods, servicios, ingress y la URL del ALB.

### 4.3 Los manifiestos

- `kubernetes/namespace.yaml`: namespace `mono-orc2` con la etiqueta `name: mono-orc2`.
- `kubernetes/deployment.yaml`: Deployment `mono-orc2`, 2 replicas, contenedor en el puerto 8080, variables de entorno, `DB_PASSWORD` desde el Secret `mono-orc2-secrets` (clave `DB_PASSWORD`), volumenes `emptyDir` para `/app/reports` y `/app/backups`, requests/limits de recursos y sondas liveness (`/actuator/health/liveness`) y readiness (`/actuator/health/readiness`).
- `kubernetes/service.yaml`: Service `mono-orc2-service`, ClusterIP, puerto 80 al 8080.
- `kubernetes/ingress.yaml`: Ingress `mono-orc2-ingress` con las anotaciones del AWS Load Balancer Controller (`kubernetes.io/ingress.class: alb`, `alb.ingress.kubernetes.io/scheme: internet-facing`), host `mono-orc2.example.com`, ruta `/` hacia `mono-orc2-service:80`. Cambie el host por su dominio real.

### 4.4 Troubleshooting

- Pods que no arrancan: `kubectl describe pod -n mono-orc2 <pod>` y `kubectl logs -n mono-orc2 deployment/mono-orc2`. `ImagePullBackOff` indica un URI incorrecto o nodos sin permiso de lectura en ECR (politica `AmazonEC2ContainerRegistryReadOnly` en el rol de los nodos). `CrashLoopBackOff` suele ser una URL o contrasena de base de datos incorrectas (la aplicacion no arranca sin `DB_PASSWORD`).
- Sondas fallando: con una base de datos inalcanzable `/actuator/health` general sera DOWN; las sondas usan los grupos liveness y readiness, que no dependen de la base de datos. Aumente `initialDelaySeconds` si el arranque es lento.
- Servicio: `kubectl get endpoints -n mono-orc2` debe listar los pods; si esta vacio, revise que el selector `app: mono-orc2` coincida.
- Ingress: `kubectl describe ingress -n mono-orc2 mono-orc2-ingress` y los logs de `aws-load-balancer-controller` en `kube-system`. Sin direccion en el ALB, revise las etiquetas de las subnets y los permisos IAM del controlador. Cree un registro DNS hacia el ALB para el host configurado.
- Escritura de informes: `/app/reports` y `/app/backups` son `emptyDir`, el contenido se pierde al reiniciar el pod. Use un PersistentVolumeClaim (EBS/EFS) si necesita persistencia.

### 4.5 Escalado y gestion

- Escalado manual: `kubectl scale deployment/mono-orc2 -n mono-orc2 --replicas=4`.
- HPA (requiere metrics-server): `kubectl autoscale deployment mono-orc2 -n mono-orc2 --cpu-percent=70 --min=2 --max=6`.
- Actualizacion continua: `kubectl set image deployment/mono-orc2 mono-orc2=<nuevo-uri> -n mono-orc2` y `kubectl rollout status deployment/mono-orc2 -n mono-orc2`.
- Rollback: `kubectl rollout undo deployment/mono-orc2 -n mono-orc2`; historial con `kubectl rollout history`.
- Nodos: `eksctl scale nodegroup --cluster mi-cluster --name <grupo> --nodes 3`.

## 5. Configuracion y variables de entorno

| Variable | Uso | Origen |
|---|---|---|
| `DB_PASSWORD` | Contrasena de la base de datos (`spring.datasource.password=${DB_PASSWORD}`) | Secret `mono-orc2-secrets` |
| `SPRING_DATASOURCE_URL` | URL JDBC | Deployment (marcador) |
| `SPRING_DATASOURCE_USERNAME` | Usuario de la base de datos | Deployment (marcador) |
| `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT`, `APP_NOTIFICATION_ENDPOINT` | Endpoints de servicios internos (`app.*.endpoint`) | Deployment (marcador) |
| `REPORT_PATH` | Carpeta de informes (por defecto `/app/reports/`) | Deployment / Dockerfile |
| `BACKUP_PATH` | Carpeta de respaldos (por defecto `/app/backups/`) | Deployment / Dockerfile |
| `SPRING_PROFILES_ACTIVE` | Perfil de Spring (`prod` en la imagen) | Deployment |
| `JAVA_OPTS` | Opciones de la JVM | Dockerfile |

Spring Boot convierte `SPRING_DATASOURCE_URL` en `spring.datasource.url` y `APP_PAYMENT_ENDPOINT` en `app.payment.endpoint`, por lo que sobrescriben `application.properties` sin cambiar el codigo. Las rutas `REPORT_PATH` y `BACKUP_PATH` sustituyen a las rutas absolutas antiguas del codigo (`ReportService`, `BookingController`).

## 6. Seguridad y buenas practicas

- La contrasena de la base de datos ya no esta en `application.properties`: se resuelve desde `DB_PASSWORD`, que viene de un Secret de Kubernetes. Considere AWS Secrets Manager con el External Secrets Operator o el CSI driver.
- Aviso: `BookingService.java` conserva constantes con credenciales y host de base de datos escritos en el codigo (fuera del alcance de esta tarea): debe retirarlos, y rotar esa contrasena, antes de produccion.
- El contenedor corre como usuario no root (`app`). Mantenga `emptyDir` o volumenes dedicados para las carpetas de escritura.
- Dependencias con CVE conocidos en `pom.xml` (log4j-core 2.14.1, commons-collections 3.2.1): actualicelas antes de exponer el servicio.
- Use un certificado ACM y HTTPS en el Ingress (`alb.ingress.kubernetes.io/certificate-arn`, `listen-ports`).
- No guarde secretos en ConfigMaps ni en el repositorio.
- Limite el acceso con roles IAM minimos y NetworkPolicies.

## 7. Notas de Java

- Imagen: build con `maven:3.8.6-openjdk-8-slim` y ejecucion con `eclipse-temurin:8-jdk`. El jar lo reempaqueta `spring-boot-maven-plugin`, por lo que se inicia con `java -jar`.
- JVM: `JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0"`. El limite del pod es 1Gi: con `-Xmx512m` queda margen para metaspace, hilos y memoria nativa. Si sube el limite de memoria, ajuste `-Xmx` (o quite `-Xmx` y deje que `MaxRAMPercentage` calcule el heap). En Java 8 `UseContainerSupport` solo existe desde 8u191 (la imagen `eclipse-temurin:8` lo cumple).
- Proceso: el ENTRYPOINT usa `exec java`, de modo que java recibe SIGTERM y Spring Boot cierra de forma ordenada.
- Perfiles: la imagen define `SPRING_PROFILES_ACTIVE=prod`; el proyecto solo tiene `application.properties`, asi que se puede cambiar el perfil sin efecto hasta que se agreguen `application-<perfil>.properties`.
- Salud: se agrego `spring-boot-starter-actuator`. Endpoints: `/actuator/health` (general), `/actuator/health/liveness` y `/actuator/health/readiness` (sondas de Kubernetes y health check del ALB), activados con `management.endpoint.health.probes.enabled=true`. Solo se expone `health`. Usan el puerto 8080 de la aplicacion.
- Puerto: `server.port=8080` en `application.properties`.
- Hibernate usa `ddl-auto=update` y `show-sql=true`: revise ambos para produccion.
