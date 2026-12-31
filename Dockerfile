# Build stage: Maven with Java 8 (Spring Boot 2.7.18, repackaged executable jar)
FROM maven:3.8.6-openjdk-8-slim AS builder
WORKDIR /workspace

COPY pom.xml .
RUN mvn -B dependency:go-offline

COPY src ./src
RUN mvn -B clean package -DskipTests

# Runtime stage
FROM amazoncorretto:8

RUN groupadd --system --gid 1001 app \
    && useradd --system --uid 1001 --gid app --no-create-home app \
    && mkdir -p /app/reports /app/backups \
    && chown -R app:app /app

WORKDIR /app
COPY --from=builder --chown=app:app /workspace/target/*.jar app.jar

ENV JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8" \
    TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    SPRING_PROFILES_ACTIVE=prod \
    LOGGING_LEVEL_ROOT=INFO \
    APP_PORT=8080 \
    REPORT_PATH=/app/reports/ \
    BACKUP_PATH=/app/backups/

USER app

EXPOSE 8080

ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]
