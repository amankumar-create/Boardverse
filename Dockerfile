# syntax=docker/dockerfile:1
# BoardVerse — one image: Flutter web frontend + Spring Boot monolith.
# Build:  docker build -t boardverse .
# Run:    docker run -p 8080:8080 boardverse
# Free tiers (Render etc.) inject $PORT; the app honours it (default 8080).

# ---------- Stage 1: Flutter web ----------
FROM ghcr.io/cirruslabs/flutter:stable AS flutter-build
WORKDIR /app
COPY app/pubspec.yaml app/pubspec.lock* ./
RUN flutter pub get
COPY app/ ./
RUN flutter build web --release --pwa-strategy=none

# ---------- Stage 2: Spring Boot jar (with Flutter web as static resources) ----------
FROM maven:3.9-eclipse-temurin-21 AS java-build
WORKDIR /build
COPY pom.xml ./
RUN mvn -q -B dependency:go-offline
COPY src ./src
# Replace the placeholder static page with the real Flutter web build,
# so the monolith serves frontend + API + WebSocket from one process/port.
COPY --from=flutter-build /app/build/web ./src/main/resources/static/
RUN mvn -q -B -DskipTests package

# ---------- Stage 3: slim runtime, tuned for 512MB free tiers ----------
FROM eclipse-temurin:21-jre-alpine
WORKDIR /app
RUN addgroup -S boardverse && adduser -S boardverse -G boardverse
COPY --from=java-build /build/target/boardverse-1.0.0.jar app.jar
USER boardverse
ENV PORT=8080 \
    JAVA_OPTS="-Xms64m -Xmx320m -XX:+UseContainerSupport -XX:+UseSerialGC -XX:MaxMetaspaceSize=128m -Djava.security.egd=file:/dev/./urandom"
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=40s \
  CMD wget -q -O /dev/null "http://localhost:${PORT}/api/games" || exit 1
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar app.jar"]
