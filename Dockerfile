# ---------- Build stage ----------
FROM maven:3.8.6-openjdk-8-slim AS build
WORKDIR /workspace

# Cache dependencies first so the layer is reused while sources change
COPY pom.xml .
RUN mvn -B dependency:go-offline

# Build the runnable Spring Boot jar (repackaged)
COPY src ./src
RUN mvn -B clean package -DskipTests

# ---------- Runtime stage ----------
FROM eclipse-temurin:8-jre

WORKDIR /app

ENV JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0" \
    TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    SPRING_PROFILES_ACTIVE=prod \
    LOGGING_LEVEL_ROOT=INFO

# Non-root user
RUN groupadd --system app && useradd --system --gid app --no-create-home --shell /bin/sh app

COPY --from=build /workspace/target/*.jar app.jar
RUN chown -R app:app /app
USER app

EXPOSE 8080

ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]
