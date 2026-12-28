# syntax=docker/dockerfile:1
# ---- Build stage: Maven on Java 8 ----
FROM maven:3.8.6-openjdk-8-slim AS builder
WORKDIR /workspace

# Resolve dependencies first so this layer is cached while only the source changes
COPY pom.xml .
RUN mvn -B dependency:go-offline

COPY src ./src
RUN mvn -B clean package -DskipTests

# ---- Runtime stage ----
FROM eclipse-temurin:8-jre

# Non-root user and the directories the application writes reports and backups to
RUN groupadd -r app && useradd -r -g app -d /app app \
    && mkdir -p /app/reports /app/backups /app/logs \
    && chown -R app:app /app

WORKDIR /app

# The spring-boot-maven-plugin repackages a runnable jar
COPY --from=builder --chown=app:app /workspace/target/*.jar app.jar

ENV JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0" \
    TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    SPRING_PROFILES_ACTIVE=default \
    LOGGING_LEVEL_ROOT=INFO \
    REPORT_PATH=/app/reports \
    BACKUP_PATH=/app/backups

USER app

EXPOSE 8080

# exec makes java the container's first process so it receives SIGTERM (graceful shutdown)
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -Dfile.encoding=UTF-8 -Duser.timezone=UTC -jar /app/app.jar"]
