# syntax=docker/dockerfile:1

# ---- Build stage: Maven on Java 8 ----
FROM maven:3.8.6-openjdk-8-slim AS builder
WORKDIR /workspace

COPY pom.xml .
RUN mvn -B dependency:go-offline

COPY src ./src
RUN mvn -B clean package -DskipTests

# ---- Runtime stage: Amazon Corretto 8 ----
FROM amazoncorretto:8

ENV TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8 -Duser.timezone=UTC" \
    SPRING_PROFILES_ACTIVE=default \
    LOGGING_LEVEL_ROOT=INFO \
    REPORT_PATH=/app/reports \
    BACKUP_PATH=/app/backups

WORKDIR /app

# Writable directories for the report and backup paths (non-root user 1000)
RUN mkdir -p /app/reports /app/backups && chown -R 1000:1000 /app

COPY --from=builder --chown=1000:1000 /workspace/target/*.jar app.jar

USER 1000:1000

EXPOSE 8080

# exec: java, not the shell, is PID 1 and receives SIGTERM for a graceful shutdown
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar app.jar"]
