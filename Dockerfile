FROM maven:3.8.6-openjdk-8-slim AS build
WORKDIR /workspace
COPY pom.xml .
RUN mvn -B dependency:go-offline
COPY . .
RUN mvn -B clean package -DskipTests

FROM eclipse-temurin:8-jre

ENV TZ=UTC
ENV LANG=C.UTF-8
ENV LC_ALL=C.UTF-8
ENV JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0"
ENV SPRING_PROFILES_ACTIVE=prod

RUN groupadd -g 1000 spring && useradd -r -g spring -u 1000 -d /app -s /usr/sbin/nologin spring && mkdir -p /app/reports /app/backups && chown -R spring:spring /app

WORKDIR /app
COPY --from=build --chown=1000:1000 /workspace/target/*.jar /app/app.jar

USER 1000
EXPOSE 8080

ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]
