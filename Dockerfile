# syntax=docker/dockerfile:1
# Build stage: Java 8 (project's java.version 1.8), Maven, Spring Boot 2.7.18 executable jar
FROM maven:3.8.6-openjdk-8-slim AS builder
WORKDIR /workspace

# Resolve dependencies first so that they are cached while only the sources change
COPY pom.xml .
RUN mvn -B dependency:go-offline

COPY src ./src
RUN mvn -B clean package -DskipTests

# Runtime stage
FROM eclipse-temurin:8-jre

ENV TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    APP_PORT=8080 \
    SPRING_PROFILES_ACTIVE=prod \
    REPORT_BASE_PATH=/app/reports/ \
    BACKUP_PATH=/app/backups/ \
    LOGGING_LEVEL_ROOT=INFO \
    JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8 -Duser.timezone=UTC"

WORKDIR /app

RUN groupadd --system app && useradd --system --gid app --home-dir /app --shell /usr/sbin/nologin app \
    && mkdir -p /app/reports /app/backups \
    && chown -R app:app /app

# spring-boot-maven-plugin repackages a runnable jar, so java -jar starts it
COPY --from=builder --chown=app:app /workspace/target/*.jar app.jar

USER app

EXPOSE 8080

# exec makes java the container's first process, so it receives SIGTERM for a graceful shutdown
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]
