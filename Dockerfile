# Build stage: Maven + JDK 8 (el proyecto usa Java 8, Spring Boot 2.7.18)
FROM maven:3.8.6-openjdk-8-slim AS builder
WORKDIR /workspace

# Primero el pom para aprovechar la cache de dependencias
COPY pom.xml .
RUN mvn -B dependency:go-offline

# Despues el codigo fuente
COPY src ./src
RUN mvn -B clean package -DskipTests

# Runtime stage
FROM eclipse-temurin:8-jdk

# Usuario sin privilegios y directorios de informes y respaldos (REPORT_PATH, BACKUP_PATH)
RUN groupadd -r app && useradd -r -g app -d /app -s /usr/sbin/nologin app \
    && mkdir -p /app/reports /app/backups /app/logs \
    && chown -R app:app /app

WORKDIR /app

COPY --from=builder /workspace/target/*.jar app.jar
RUN chown app:app app.jar

ENV JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8" \
    TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    SPRING_PROFILES_ACTIVE=prod \
    LOGGING_LEVEL_ROOT=INFO \
    REPORT_PATH=/app/reports/ \
    BACKUP_PATH=/app/backups/

USER app

EXPOSE 8080

# exec: java es el proceso principal y recibe SIGTERM para un apagado ordenado
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]
