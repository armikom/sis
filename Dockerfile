# ---- Stage 0: Flutter web app (mobile/ → served under /app/) ----
FROM debian:bookworm-slim AS flutter
ARG FLUTTER_VERSION=3.50.1
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl git unzip xz-utils \
    && rm -rf /var/lib/apt/lists/*
RUN curl -fsSL "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" \
      | tar -xJ -C /opt \
    && git config --global --add safe.directory /opt/flutter
ENV PATH=/opt/flutter/bin:$PATH
RUN flutter config --no-analytics --no-cli-animations && flutter precache --web
WORKDIR /mobile
# Dependencies first (cached layer)
COPY mobile/pubspec.yaml mobile/pubspec.lock ./
RUN flutter pub get
COPY mobile/ ./
# No CDN: the server's Content-Security-Policy only allows same-origin resources.
RUN flutter build web --release --base-href /app/ --no-web-resources-cdn --no-source-maps \
    && rm -rf build/web/canvaskit/*.symbols build/web/.last_build_id

# ---- Stage 1: build ----
FROM eclipse-temurin:21-jdk-alpine AS build
WORKDIR /build

# Maven wrapper + POM (cached layer)
COPY mvnw pom.xml ./
COPY .mvn .mvn
RUN chmod +x mvnw && ./mvnw dependency:go-offline -B

# Frontend sources (separate layer for caching)
COPY frontend/package.json frontend/package-lock.json* frontend/
# Backend + frontend sources
COPY src src
COPY frontend frontend
# Flutter web build → static/app (packaged by the resources plugin next to the Angular build)
COPY --from=flutter /mobile/build/web src/main/resources/static/app

RUN ./mvnw clean package -DskipTests -B

# ---- Stage 2: runtime ----
FROM eclipse-temurin:21-jre-alpine
WORKDIR /app
COPY --from=build /build/target/sis-*.jar app.jar
RUN addgroup -S sis && adduser -S sis -G sis
RUN mkdir -p /app/data/frames && chown -R sis:sis /app
USER sis
EXPOSE 8080
ENV JAVA_OPTS="-XX:MaxRAMPercentage=75.0"
ENTRYPOINT ["sh", "-c", "java $JAVA_OPTS -jar app.jar"]
