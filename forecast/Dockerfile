# Revisa cada semana si hay contratos nuevos y rehace el boletín que lee el servidor.
FROM python:3.13.18-slim-trixie AS build
WORKDIR /src
COPY forecast/pyproject.toml .
COPY forecast/src src
RUN python -m venv --without-pip /venv && pip --python /venv/bin/python install --no-cache-dir .

FROM python:3.13.18-slim-trixie
RUN apt-get update && apt-get upgrade -y && rm -rf /var/lib/apt/lists/* \
  && useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin botica \
  && install -d -o 10001 /descargas /boletin \
  && pip uninstall --yes --root-user-action ignore pip
COPY --from=build /venv /venv
COPY catalogs /catalogs
# DuckDB escribe aquí si le falta memoria.
WORKDIR /descargas
USER 10001
ENV PYTHONUNBUFFERED=1
ENTRYPOINT ["/venv/bin/botica-forecast"]
CMD ["update", "--catalogs", "/catalogs", "--target", "/boletin", "--folder", "/descargas", "--every-days", "7"]
