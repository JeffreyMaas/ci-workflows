# syntax=docker/dockerfile:1
# Kotlin/Java with Maven. A jar runs on any CPU, so it builds on the runner's own CPU
# ($BUILDPLATFORM); only the JRE base image is per platform. Tests already ran in jvm-ci.

FROM --platform=$BUILDPLATFORM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /src
COPY pom.xml .
RUN --mount=type=cache,target=/root/.m2 mvn -B -q dependency:go-offline
COPY src ./src
# Adjust the jar name if the build produces more than one (e.g. original-*.jar next to a fat jar).
RUN --mount=type=cache,target=/root/.m2 mvn -B -DskipTests package && \
    cp target/*.jar /app.jar

# Multi-platform (amd64 + arm64).
FROM eclipse-temurin:21-jre
COPY --from=build /app.jar /app.jar
USER 1000
ENTRYPOINT ["java", "-jar", "/app.jar"]

# Gradle: build with gradle:8-jdk21 (or ./gradlew) and copy build/libs/*.jar instead.
