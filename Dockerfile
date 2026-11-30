# ---- Build stage: Maven on Java 8 ----
FROM maven:3.8.6-openjdk-8-slim AS builder
WORKDIR /workspace

# Resolve dependencies first so that this layer is cached
COPY pom.xml .
RUN mvn -B dependency:go-offline

COPY src ./src
RUN mvn -B clean package -DskipTests \
    && mkdir -p /workspace/reports /workspace/backups

# ---- Runtime stage ----
FROM amazoncorretto:8
WORKDIR /app

ENV JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8" \
    TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    SPRING_PROFILES_ACTIVE=prod \
    LOGGING_LEVEL_ROOT=INFO \
    APP_PORT=8080 \
    REPORT_PATH=/app/reports \
    BACKUP_PATH=/app/backups

# spring-boot-maven-plugin repackages a runnable jar, so java -jar is enough
COPY --from=builder --chown=1000:1000 /workspace/target/*.jar app.jar
# Writable directories for the report and backup paths (REPORT_PATH, BACKUP_PATH)
COPY --from=builder --chown=1000:1000 /workspace/reports /app/reports
COPY --from=builder --chown=1000:1000 /workspace/backups /app/backups

# Non-root user
USER 1000:1000

EXPOSE 8080

# exec makes java the first process, so it receives SIGTERM for a graceful shutdown
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]
