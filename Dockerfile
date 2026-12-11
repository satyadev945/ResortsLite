# syntax=docker/dockerfile:1
# ---- Build stage: Maven on Java 8 (the project's java.version is 1.8) ----
FROM maven:3.8.6-openjdk-8-slim AS builder
WORKDIR /workspace

# Resolve dependencies first so that they are cached between source changes
COPY pom.xml .
RUN mvn -B dependency:go-offline

COPY src ./src
RUN mvn -B clean package -DskipTests

# ---- Runtime stage ----
FROM eclipse-temurin:8-jre

ENV TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    SPRING_PROFILES_ACTIVE=default \
    LOGGING_LEVEL_ROOT=INFO \
    REPORT_BASE_PATH=/app/reports/ \
    BACKUP_PATH=/app/backups/ \
    JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8 -Duser.timezone=UTC"

WORKDIR /app

RUN groupadd --system app && useradd --system --gid app --home-dir /app app \
    && mkdir -p /app/reports /app/backups \
    && chown -R app:app /app

# spring-boot-maven-plugin repackages a runnable jar
COPY --from=builder --chown=app:app /workspace/target/*.jar app.jar

USER app

EXPOSE 8080

ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar app.jar"]
