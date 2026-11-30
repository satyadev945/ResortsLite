# syntax=docker/dockerfile:1

# ---- Build stage: Maven on Java 8 ----
FROM maven:3.8.6-openjdk-8-slim AS builder
WORKDIR /workspace

# Resolve the dependencies first so that this layer is cached
COPY pom.xml .
RUN mvn -B dependency:go-offline

# Build the runnable Spring Boot jar (spring-boot-maven-plugin repackage)
COPY src ./src
RUN mvn -B clean package -DskipTests

# ---- Runtime stage ----
FROM eclipse-temurin:8-jdk-alpine

LABEL org.opencontainers.image.title="mono-jav-mqqsl-db-3" \
      org.opencontainers.image.description="ResortsLite Spring Boot application"

ENV TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8 -Duser.timezone=UTC" \
    SPRING_PROFILES_ACTIVE=prod \
    LOGGING_LEVEL_ROOT=INFO \
    APP_PORT=8080 \
    REPORT_PATH=/app/reports/ \
    BACKUP_PATH=/app/backups/

WORKDIR /app

# Non-root user and the writable directories the application uses
RUN addgroup -S -g 1000 app && adduser -S -u 1000 -G app app \
    && mkdir -p /app/reports /app/backups \
    && chown -R app:app /app

COPY --from=builder --chown=app:app /workspace/target/*.jar app.jar

USER app

EXPOSE 8080

# exec: java (not the shell) is the first process and receives SIGTERM for a graceful shutdown
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]
