# Build stage
FROM maven:3.8.6-openjdk-8-slim AS builder

WORKDIR /workspace

# Copy pom.xml first for dependency caching
COPY pom.xml .

# Download dependencies
RUN mvn dependency:go-offline -B

# Copy source code
COPY src ./src

# Build the jar (skip tests for container build)
RUN mvn clean package -DskipTests

# Runtime stage
FROM eclipse-temurin:8-jdk-alpine

# Create non-root user
RUN addgroup -S appgroup && adduser -S appuser -G appgroup

WORKDIR /app

# Copy the built jar
COPY --from=builder /workspace/target/*.jar app.jar

# Create directories for reports and backups (writable by non-root user)
RUN mkdir -p /app/reports /app/backups /app/logs && \
    chown -R appuser:appgroup /app

USER appuser

# Expose the application port
EXPOSE 8080

# Environment variables
ENV TZ=UTC \
    JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0" \
    SPRING_PROFILES_ACTIVE=prod \
    APP_PORT=8080

# Graceful shutdown: use exec form so Java receives SIGTERM directly
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar app.jar"]
