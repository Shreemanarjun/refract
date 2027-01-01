# syntax=docker/dockerfile:1

FROM dart:3.13.7 AS build
WORKDIR /app

COPY pubspec.yaml pubspec.lock analysis_options.yaml ./
RUN dart pub get

COPY lib ./lib
COPY web ./web
COPY test ./test
RUN dart pub global activate jaspr_cli 0.23.4 && jaspr build

FROM node:22-alpine AS runtime
WORKDIR /app
ENV NODE_ENV=production
ENV PORT=3000

COPY --from=build /app/build/jaspr ./public
COPY server.mjs ./server.mjs
COPY netlify/functions/opencode-go-ai.mjs ./netlify/functions/opencode-go-ai.mjs

EXPOSE 3000
USER node
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD wget -q -O /dev/null http://127.0.0.1:3000/healthz || exit 1
CMD ["node", "server.mjs"]
