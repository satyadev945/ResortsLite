# syntax=docker/dockerfile:1
# ---- Build stage: Maven on Java 8 ----
FROM maven:3.8.6-openjdk-8-slim AS builder
WORKDIR /workspace

# Resolve dependencies first so this layer is cached
COPY pom.xml .
RUN mvn -B dependency:go-offline

# Build the Spring Boot executable jar (spring-boot-maven-plugin repackage)
COPY src ./src
RUN mvn -B clean package -DskipTests

# ---- Runtime stage ----
FROM eclipse-temurin:8-jre

ENV TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    SPRING_PROFILES_ACTIVE=prod \
    LOGGING_LEVEL_ROOT=INFO \
    REPORT_PATH=/app/reports \
    BACKUP_PATH=/app/backups \
    JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8 -Duser.timezone=UTC"

WORKDIR /app

RUN groupadd --system --gid 1001 app \
    && useradd --system --uid 1001 --gid app --no-create-home app \
    && mkdir -p /app/reports /app/backups /app/logs \
    && chown -R app:app /app

COPY --from=builder --chown=app:app /workspace/target/*.jar app.jar

USER app

EXPOSE 8080

# exec makes java the first process so it receives SIGTERM for a graceful shutdown
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]
