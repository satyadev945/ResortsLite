# Build stage: compile and package the Spring Boot application
FROM maven:3.9.4-eclipse-temurin-8 AS builder

WORKDIR /workspace

# Copy pom.xml first to leverage Docker layer caching
COPY pom.xml .
COPY src ./src

# Build the runnable jar (spring-boot-maven-plugin repackage)
RUN mvn clean package -DskipTests

# Runtime stage: run the application
FROM eclipse-temurin:8-jdk

WORKDIR /app

# Create non-root user
RUN addgroup --system appgroup && adduser --system --ingroup appgroup appuser

# Copy the runnable jar from the builder stage
COPY --from=builder /workspace/target/resortsLite-1.0.0.jar app.jar

# Create directories for reports and backups (used by env-var paths)
RUN mkdir -p /app/reports /app/backups && \
    chown -R appuser:appgroup /app

USER appuser

# Expose the application port
EXPOSE 8080

# JVM settings for container
ENV JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0"
ENV TZ=UTC
ENV SPRING_PROFILES_ACTIVE=prod

# Health check endpoint is /actuator/health
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -Djava.security.egd=file:/dev/./urandom -jar app.jar"]
