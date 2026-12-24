# Una sola imagen: la página y el servidor que recibe los avisos.
ARG GLEAM=ghcr.io/gleam-lang/gleam:v1.19.2-scratch
FROM ${GLEAM} AS gleam

FROM node:24.24.0-alpine3.25 AS web
COPY --from=gleam /bin/gleam /usr/local/bin/gleam
WORKDIR /src
COPY core core
COPY web/package.json web/package-lock.json web/gleam.toml web/manifest.toml web/
WORKDIR /src/web
RUN npm ci --ignore-scripts --no-audit --no-fund && gleam deps download
COPY web .
# "/" quiere decir que la API está en la misma dirección que la página.
RUN VITE_BOTICA_API=/ npm run build

FROM erlang:28.5.0.11-alpine AS server
COPY --from=gleam /bin/gleam /usr/local/bin/gleam
WORKDIR /src
COPY core core
COPY server/gleam.toml server/manifest.toml server/
WORKDIR /src/server
RUN gleam deps download
COPY server/src src
COPY server/priv priv
RUN gleam export erlang-shipment

FROM erlang:28.5.0.11-alpine
RUN apk upgrade --no-cache && adduser -D -H -u 10001 botica
COPY --from=server /src/server/build/erlang-shipment /app
COPY --from=web /src/web/dist /app/site
# Esta carpeta se comparte con el servicio que actualiza el boletín, que corre con el mismo usuario.
RUN chown -R 10001 /app/site/bulletin
USER 10001
ENV BOTICA_SITE=/app/site BOTICA_INTERFACE=0.0.0.0 PORT=8000
EXPOSE 8000
HEALTHCHECK --interval=10s --timeout=3s --start-period=15s --retries=5 \
  CMD ["wget", "-q", "-O", "/dev/null", "http://127.0.0.1:8000/health"]
ENTRYPOINT ["/app/entrypoint.sh"]
CMD ["run"]
