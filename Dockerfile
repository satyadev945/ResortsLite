# Build stage: Maven + JDK 8 (el proyecto compila con java.version 1.8)
FROM maven:3.8.6-openjdk-8-slim AS builder
WORKDIR /workspace

# Dependencias primero para aprovechar la cache de capas
COPY pom.xml .
RUN mvn -B dependency:go-offline

COPY src ./src
# spring-boot-maven-plugin (repackage) produce un jar ejecutable
RUN mvn -B clean package -DskipTests

# Runtime stage
FROM eclipse-temurin:8-jre

ENV TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    SPRING_PROFILES_ACTIVE=prod \
    JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8 -Duser.timezone=UTC" \
    REPORT_PATH=/app/reports \
    BACKUP_PATH=/app/backups

WORKDIR /app

# Usuario sin privilegios y directorios de datos escribibles
RUN groupadd -r -g 1001 appgroup \
    && useradd -r -u 1001 -g appgroup appuser \
    && mkdir -p /app/reports /app/backups \
    && chown -R appuser:appgroup /app

COPY --from=builder --chown=appuser:appgroup /workspace/target/*.jar app.jar

USER appuser

EXPOSE 8080

# exec: java es el proceso principal y recibe SIGTERM para el apagado ordenado
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]
