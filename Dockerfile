# syntax=docker/dockerfile:1
# Refract is Dart end to end: Jaspr builds the web client and Dox compiles the
# server (bin/server.dart) into a native bundle. The runtime image is Debian
# slim with only CA certificates and curl for the health check.

FROM dart:3.13.7 AS build

WORKDIR /app
ENV PUB_CACHE=/root/.pub-cache

COPY pubspec.yaml pubspec.lock analysis_options.yaml ./
RUN dart pub get

COPY bin ./bin
COPY lib ./lib
COPY web ./web

# Build the client first, keep it in public/ (dox build wipes build/), then
# compile the Dox server and its native TLS/HTTP assets into build/bundle.
RUN dart pub global activate jaspr_cli 0.23.4 \
    && jaspr build \
    && cp -r build/jaspr public \
    && dart pub global activate dox 3.3.0 \
    && PATH="$PATH:$PUB_CACHE/bin" dox build

FROM debian:bookworm-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY --from=build /app/build/bundle ./
COPY --from=build /app/public ./public

ENV PORT=3000 HOST=0.0.0.0
EXPOSE 3000
USER 10001:10001

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=5 \
  CMD curl -fsS "http://127.0.0.1:${PORT}/healthz" || exit 1

CMD ["./bin/server"]
