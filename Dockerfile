# syntax=docker/dockerfile:1

# ---- Build stage: Maven with JDK 8 ----
FROM maven:3.8.6-openjdk-8-slim AS builder
WORKDIR /workspace

# Resolve dependencies first so this layer is cached until the pom changes
COPY pom.xml .
RUN mvn -B dependency:go-offline

COPY src ./src
RUN mvn -B clean package -DskipTests

# Writable directories for reports and backups, owned by the runtime user in the next stage
RUN mkdir -p /workspace/fs/reports /workspace/fs/backups

# ---- Runtime stage ----
FROM amazoncorretto:8

WORKDIR /app

# Runnable Spring Boot jar (spring-boot-maven-plugin repackage) and the writable data folders, owned by uid 1000
COPY --from=builder --chown=1000:1000 /workspace/target/*.jar app.jar
COPY --from=builder --chown=1000:1000 /workspace/fs/reports /app/reports
COPY --from=builder --chown=1000:1000 /workspace/fs/backups /app/backups

ENV JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8 -Duser.timezone=UTC" \
    TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    SPRING_PROFILES_ACTIVE=prod \
    APP_PORT=8080 \
    REPORT_BASE_PATH=/app/reports/ \
    BACKUP_PATH=/app/backups/ \
    LOGGING_LEVEL_ROOT=INFO

# Non-root user (numeric, so Kubernetes can verify runAsNonRoot)
USER 1000:1000

EXPOSE 8080

# exec makes java the first process, so it receives SIGTERM for a graceful shutdown
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]
