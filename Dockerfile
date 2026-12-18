FROM maven:3.8.6-openjdk-8-slim AS builder
WORKDIR /workspace
COPY pom.xml .
RUN mvn -B dependency:go-offline
COPY src ./src
RUN mvn -B clean package -DskipTests

FROM eclipse-temurin:8-jdk-alpine
WORKDIR /app
RUN addgroup -S app && adduser -S -G app app \
    && mkdir -p /app/reports /app/backups /app/config /app/logs \
    && chown -R app:app /app
COPY --from=builder /workspace/target/*.jar app.jar
RUN chown app:app /app/app.jar
ENV JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Dfile.encoding=UTF-8" \
    TZ=UTC \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    SPRING_PROFILES_ACTIVE=default \
    LOGGING_LEVEL_ROOT=INFO \
    SPRING_CONFIG_ADDITIONAL_LOCATION=optional:file:/app/config/
USER app
EXPOSE 8080
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]
