# Servidor de pnote: reenvío ciego (solo bytes cifrados) + la app web.
#   docker build -t pnote . && docker run -p 8080:8080 -v pnote-data:/data pnote
# Detrás de un proxy con https (Traefik en Dokploy): la web queda en https://dominio/,
# el reenvío en wss://dominio/relay y, para conectar el móvil con un QR,
# https://dominio/connetti. Plantilla de Dokploy en dokploy/pirecord/.
#
# Multiplataforma (linux/amd64 y linux/arm64) sin emulación: la web no depende de la
# arquitectura y el servidor se compila en cruzado con `dart compile exe --target-arch`.

# La misma versión de Flutter que en desarrollo (las imágenes públicas van por detrás).
ARG FLUTTER_VERSION=3.47.9

# 1) App web, sin CDN: todo sale de este servidor.
FROM --platform=$BUILDPLATFORM debian:bookworm-slim AS web
ARG FLUTTER_VERSION
RUN apt-get update \
 && apt-get install -y --no-install-recommends git curl unzip xz-utils ca-certificates \
 && rm -rf /var/lib/apt/lists/*
RUN git clone --depth 1 --branch ${FLUTTER_VERSION} https://github.com/flutter/flutter.git /flutter
ENV PATH=/flutter/bin:$PATH
RUN flutter config --no-analytics --no-cli-animations >/dev/null \
 && flutter precache --web --no-android --no-ios --no-linux --no-windows --no-macos --no-fuchsia
WORKDIR /app
COPY pubspec.yaml pubspec.lock ./
COPY relay/pubspec.yaml relay/pubspec.lock ./relay/
COPY packages/tinyasr/pubspec.yaml ./packages/tinyasr/
RUN flutter pub get
COPY . .
# El paquete web del móvil no hace falta dentro de la propia web.
RUN : > assets/web_bundle.bin && flutter build web --release --no-web-resources-cdn

# 2) Servidor, compilado a ejecutable nativo para la arquitectura de destino.
FROM --platform=$BUILDPLATFORM dart:stable AS relay
ARG TARGETARCH
WORKDIR /relay
COPY relay/pubspec.yaml relay/pubspec.lock ./
RUN dart pub get
COPY relay/ ./
RUN dart compile exe bin/relay.dart --target-os linux \
      --target-arch "$([ "$TARGETARCH" = amd64 ] && echo x64 || echo "${TARGETARCH:-x64}")" \
      -o /relay/server

# Bibliotecas del sistema que necesita el ejecutable, de la arquitectura de destino.
FROM dart:stable AS runtime

# 3) Imagen final mínima.
FROM scratch
COPY --from=runtime /runtime/ /
COPY --from=relay /relay/server /app/server
COPY --from=web /app/build/web /app/web
ENV PORT=8080 DATA_DIR=/data WEB_DIR=/app/web
VOLUME /data
EXPOSE 8080
ENTRYPOINT ["/app/server"]
