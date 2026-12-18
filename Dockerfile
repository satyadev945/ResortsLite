# Build stage: Maven on Java 8
FROM maven:3.8.6-openjdk-8-slim AS builder
WORKDIR /workspace

# Resolve dependencies first so this layer is cached while only the sources change
COPY pom.xml .
RUN mvn -B dependency:go-offline

COPY src ./src
RUN mvn -B clean package -DskipTests

# Runtime stage
FROM eclipse-temurin:8-jre

ENV TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    SPRING_PROFILES_ACTIVE=default \
    DATA_PATH=/app/data \
    JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8 -Duser.timezone=UTC"

WORKDIR /app

# Non-root user; DATA_PATH is the mount point of the persistent volume
RUN groupadd --system --gid 1000 app \
    && useradd --system --uid 1000 --gid app --home-dir /app app \
    && mkdir -p /app/data \
    && chown -R app:app /app

# The spring-boot-maven-plugin repackages a runnable jar
COPY --from=builder --chown=app:app /workspace/target/resortsLite-1.0.0.jar app.jar

USER app

EXPOSE 8080

# exec: java, not the shell, is the first process and receives SIGTERM for a graceful shutdown
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]
