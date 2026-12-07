# syntax=docker/dockerfile:1

# ---- Build stage: Maven on Java 8 (the project's java.version is 1.8) ----
FROM maven:3.8.6-openjdk-8-slim AS builder
WORKDIR /workspace

# Resolve dependencies first so this layer is cached while only the sources change
COPY pom.xml .
RUN mvn -B dependency:go-offline

COPY src ./src
RUN mvn -B clean package -DskipTests

# ---- Runtime stage ----
FROM eclipse-temurin:8-jre

# Non-root user; report and backup directories (REPORT_PATH, BACKUP_PATH) are writable by it
RUN groupadd --system app && useradd --system --gid app --home-dir /app --shell /usr/sbin/nologin app \
    && mkdir -p /app/reports /app/backups \
    && chown -R app:app /app

WORKDIR /app

# spring-boot-maven-plugin repackages target/resortsLite-1.0.0.jar into a runnable jar
COPY --from=builder --chown=app:app /workspace/target/*.jar app.jar

ENV JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8 -Duser.timezone=UTC" \
    TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    SPRING_PROFILES_ACTIVE=prod \
    LOGGING_LEVEL_ROOT=INFO \
    SERVER_PORT=8080 \
    REPORT_PATH=/app/reports \
    BACKUP_PATH=/app/backups

USER app

EXPOSE 8080

# exec: java (not the shell) is the first process and receives SIGTERM for a graceful shutdown
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]
