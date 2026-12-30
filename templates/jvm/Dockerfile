# syntax=docker/dockerfile:1
# Shared JVM template (Kotlin or Java), used by docker-image.yml with `dockerfile-template: jvm`.
# Java 25 (LTS): builds on Temurin JDK 25, runs on a Java 25 JRE.
#
# The build tool is detected like jvm-ci does: pom.xml → Maven, gradlew → Gradle (the wrapper
# is required: it pins the Gradle version).
#
# Build args (docker-image.yml `build-args`):
#   JAR           the jar to run, a path or glob relative to the context. Default: the one jar in
#                 target/ (Maven) or build/libs/ (Gradle) that is not original-*, *-plain,
#                 *-sources, *-javadoc or *-tests.
#   APK_PACKAGES  extra Alpine packages, runtime-alpine target only.
#
# Runtime (docker-image.yml `target`):
#   runtime-distroless  default. glibc, nonroot, no shell or package manager.
#   runtime-alpine      a shell and apk, with APK_PACKAGES installed; musl libc.
#
# Tests run in jvm-ci, so the image build skips them. A jar runs on any CPU, so the build runs on
# the runner's own CPU ($BUILDPLATFORM); only the JRE image is per platform.
# Base images are pinned by digest and kept up to date by Dependabot (7-day cooldown).

# Collects only the build files (every pom.xml / Gradle script, the wrapper, version catalogs),
# with their paths. This stage reruns on any change, but its output only changes when a build
# file does, so the dependency layer below stays cached.
FROM --platform=$BUILDPLATFORM maven:3.10.3-eclipse-temurin-25@sha256:76d19431f9ac48f100fc7b0ba10590c643816dfbe302edc8edeca954c4772cbd AS buildfiles
WORKDIR /src
COPY . .
RUN mkdir /out && find . \( -name target -o -name build -o -name .gradle -o -name node_modules \) -prune -o \
      -type f \( -name pom.xml -o -name '*.gradle' -o -name '*.gradle.kts' -o -name gradle.properties \
      -o -name gradlew -o -path './gradle/*' \) -exec cp --parents {} /out/ \;

FROM --platform=$BUILDPLATFORM maven:3.10.3-eclipse-temurin-25@sha256:76d19431f9ac48f100fc7b0ba10590c643816dfbe302edc8edeca954c4772cbd AS build
WORKDIR /src
COPY --from=buildfiles /out/ ./
# Not every build resolves fully ahead of time (e.g. modules depending on each other): what is
# missing downloads during the build instead.
RUN if [ -f pom.xml ]; then mvn -B -q dependency:go-offline; \
    elif [ -f gradlew ]; then ./gradlew --no-daemon -q dependencies > /dev/null; \
    fi || echo "Dependencies not fully resolved ahead of the build: the rest downloads during it"
COPY . .
ARG JAR=""
RUN set -eu; \
    if [ -f pom.xml ]; then mvn -B -DskipTests package; out=target; \
    elif [ -f gradlew ]; then ./gradlew --no-daemon -x test build; out=build/libs; \
    else echo "No pom.xml or gradlew at the context root" >&2; exit 1; fi; \
    if [ -n "$JAR" ]; then set -- $JAR; \
    else set -- $(find "$out" -maxdepth 1 -name '*.jar' ! -name 'original-*' ! -name '*-plain.jar' \
           ! -name '*-sources.jar' ! -name '*-javadoc.jar' ! -name '*-tests.jar'); fi; \
    if [ $# -ne 1 ] || [ ! -f "$1" ]; then \
      echo "Expected exactly one jar, found: ${*:-none}. Set the JAR build arg." >&2; exit 1; fi; \
    cp "$1" /app.jar

FROM eclipse-temurin:25.0.5.1_2-jre-alpine@sha256:69c2a26e9894016e274c880fa542956d005b3755f84db765145185e87405bd89 AS runtime-alpine
# Alpine's fixed packages, not only those in the base image. OS_PACKAGES_REFRESH changes on every
# docker-image.yml run, so the build cache never keeps an old upgrade.
ARG OS_PACKAGES_REFRESH=""
RUN apk upgrade --no-cache
ARG APK_PACKAGES=""
RUN if [ -n "$APK_PACKAGES" ]; then apk add --no-cache $APK_PACKAGES; fi
COPY --from=build /app.jar /app/app.jar
# The JVM sizes its heap from the container's memory limit; the default (25%) wastes most of it.
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75"
# Numeric UID so Kubernetes runAsNonRoot can verify the user is not root.
USER 65532:65532
ENTRYPOINT ["java", "-jar", "/app/app.jar"]

# Last stage: the default when no target is given.
FROM gcr.io/distroless/java25-debian13:nonroot@sha256:1824306a43ade0e23658a606e8b6bd4422778a5e5d437cfc7c4035dce32396ca AS runtime-distroless
COPY --from=build /app.jar /app/app.jar
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75"
USER 65532:65532
ENTRYPOINT ["/usr/bin/java", "-jar", "/app/app.jar"]
