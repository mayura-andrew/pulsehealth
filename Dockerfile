# One multi-stage Dockerfile for every service:
#   docker build --build-arg SERVICE=vitals-processor -t vitals-processor:dev .
#
# Stage 1 (build) has Maven, the JDK and the source code.
# Stage 2 (runtime) has ONLY a JRE, our JAR and the monitoring agent:
#   - no compiler, no Maven, no source, no shell  -> far fewer CVEs for Trivy to find
#   - runs as an unprivileged user (uid 65532)    -> an exploit doesn't start as root

# ---------- stage 1: build ----------
FROM maven:3.10.0-eclipse-temurin-27 AS build
ARG SERVICE
ARG AI_AGENT_VERSION=3.7.10
WORKDIR /src

# Copy POMs first so dependency downloads are cached between code changes
COPY pom.xml .
COPY services/common-model/pom.xml services/common-model/
COPY services/common-azure/pom.xml services/common-azure/
COPY services/vitals-processor/pom.xml services/vitals-processor/
COPY services/alert-service/pom.xml services/alert-service/
COPY services/audit-archiver/pom.xml services/audit-archiver/
COPY services/device-simulator/pom.xml services/device-simulator/
COPY services/patient-service/pom.xml services/patient-service/
RUN mvn -B -q -pl services/${SERVICE} -am dependency:go-offline || true

COPY services services
COPY security security
RUN mvn -B -q -pl services/${SERVICE} -am package -DskipTests \
 && cp services/${SERVICE}/target/${SERVICE}-*.jar /app.jar

# Azure Application Insights Java agent: JVM, HTTP, dependency and log telemetry, no code changes
RUN mvn -B -q dependency:copy \
      -Dartifact=com.microsoft.azure:applicationinsights-agent:${AI_AGENT_VERSION} \
      -DoutputDirectory=/agent \
 && mv /agent/applicationinsights-agent-${AI_AGENT_VERSION}.jar /agent/applicationinsights-agent.jar

# ---------- stage 2: runtime ----------
# Distroless: Google's minimal image with just a Java 21 runtime; ":nonroot" runs as uid 65532.
FROM gcr.io/distroless/java21-debian12:nonroot
WORKDIR /app
COPY --from=build --chown=65532:65532 /app.jar /app/app.jar
COPY --from=build --chown=65532:65532 /agent/applicationinsights-agent.jar /app/applicationinsights-agent.jar
USER 65532:65532

# Size the heap from the container's memory limit, not the host's
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75", "-XX:+ExitOnOutOfMemoryError", "-jar", "/app/app.jar"]
# In Azure, Container Apps sets:
#   JAVA_TOOL_OPTIONS=-javaagent:/app/applicationinsights-agent.jar
#   APPLICATIONINSIGHTS_CONNECTION_STRING=...  APPLICATIONINSIGHTS_ROLE_NAME=<service>
