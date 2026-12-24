# botica

Qué medicinas faltan en los hospitales públicos del Ecuador: lo que publica el Ministerio, lo que encuentra la gente en la farmacia y las compras que ya van tarde.

[![CI](https://github.com/DiegoFranciscoG/botica/actions/workflows/ci.yml/badge.svg)](https://github.com/DiegoFranciscoG/botica/actions/workflows/ci.yml)
![Gleam](https://img.shields.io/badge/Gleam-1.19-FFAFF3)
![Erlang/OTP](https://img.shields.io/badge/Erlang%2FOTP-28-A90533)
![Lustre](https://img.shields.io/badge/Lustre-5.8-292D3E)
![Python](https://img.shields.io/badge/Python-3.12+-3776AB)
![DuckDB](https://img.shields.io/badge/DuckDB-2.0-FFF000)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-18-4169E1)
![Licencia](https://img.shields.io/badge/licencia-MIT-blue)

**Demo:** [diegofranciscog.github.io/botica](https://diegofranciscog.github.io/botica/). No necesita cuenta. Es una copia de muestra y sin servidor: los porcentajes son los publicados, las compras y los hospitales "de Muestra" son inventados, y los avisos se quedan en tu navegador.

![Portada: una percha de botica con frascos de porcelana y un hueco con el titular "Aquí iba el paracetamol"](docs/img/portada.webp)

![El mueble de las provincias: 24 casilleros con frascos llenos hasta donde llega el abastecimiento de cada una](docs/img/mueble.webp)

![En el teléfono: portada, mueble, un hospital con sus dos mediciones y el aviso escrito como una frase](docs/img/telefono.webp)

## Problema que resuelve

- El 31 de agosto de 2025 el Ministerio de Salud tenía 822 cajas de paracetamol de 500 mg y necesitaba 4,3 millones.
- En febrero de 2026 ninguna provincia llegaba a la mitad de abastecimiento en medicinas esenciales.
- No hay una página oficial donde ver qué falta en cada hospital. Las cifras salen por la prensa, cada varios meses.
- Quien va a la farmacia se entera en la ventanilla, y lo que descubre no le sirve a nadie más.

Fuentes, fechas y supuestos en [docs/investigacion.md](docs/investigacion.md).

## Funcionalidades

- **El mueble.** Un mapa de 24 casilleros, uno por provincia, con el abastecimiento de medicinas vitales y esenciales.
- **Buscar.** 804 medicinas de la lista oficial, hospitales y provincias, sin tildes y con el teclado.
- **Avisar.** Contar cómo fue la visita llenando una frase. No pide nombre, cédula ni teléfono. Se publica cuando coinciden tres personas y caduca a las tres semanas.
- **En vivo.** Un aviso nuevo aparece en todas las páginas abiertas sin recargar.
- **Compras que ya tocaban.** Cada cuánto compra un hospital cada medicina, cuándo tocaba la siguiente y qué pasó antes en casos parecidos.
- **Pedir explicaciones.** Arma la carta de acceso a la información pública, lista para imprimir. Lo que se escribe no sale del navegador.
- **Datos abiertos.** Los avisos confirmados se descargan en CSV y el boletín son archivos JSON.

![El aviso: "Fui a la farmacia del Hospital de Muestra Tocte a pedir Losartán 50 mg y no había. Eso fue hoy"](docs/img/avisar.webp)

![La carta para pedir explicaciones por escrito, con la hoja al lado](docs/img/carta.webp)

Cada dato dice de quién es, con su color en toda la página: azul lo oficial, rosado lo que cuenta la gente, café lo que calcula botica.

## Arquitectura

```mermaid
flowchart LR
    sercop[("Contratos del SERCOP<br/>OCDS, un archivo por año")]
    prensa["Informes del Ministerio<br/>publicados por la prensa"]

    subgraph py["forecast: Python"]
        lee["DuckDB<br/>limpia y arma series"]
        modelo["scikit-learn<br/>examen contra la regla simple"]
        lee --> modelo
    end

    boletin["Boletín<br/>archivos JSON"]

    subgraph gleam["Gleam"]
        core["core<br/>reglas compartidas"]
        web["web: Lustre<br/>compila a JavaScript"]
        server["server: Wisp y Mist<br/>corre en Erlang"]
        core --- web
        core --- server
    end

    bd[("PostgreSQL<br/>avisos sin identidad")]

    sercop --> lee
    prensa -- "catalogs/" --> modelo
    modelo --> boletin
    boletin --> web
    boletin --> server
    web -- "aviso" --> server --- bd
    server -- "novedades en vivo (SSE)" --> web
```

| Carpeta | Qué contiene |
|---|---|
| [`core/`](core) | Fechas, formato del boletín, reglas de los avisos, búsqueda y carta. El mismo código corre en el servidor (Erlang) y en la página (JavaScript). |
| [`server/`](server) | API de avisos, novedades en vivo y migraciones, bajo un supervisor de OTP. |
| [`web/`](web) | La página en Lustre. Funciona con o sin servidor. |
| [`forecast/`](forecast) | Lee los contratos, calcula cada cuánto compra cada hospital y examina el modelo. |
| [`catalogs/`](catalogs) | Provincias, hospitales, medicinas y fuentes, en CSV. |
| [`art/`](art) | La percha y los frascos, modelados con Blender desde Python. |
| [`seeds/`](seeds) | Avisos inventados para la muestra. |

## Stack y por qué

| Tecnología | Por qué |
|---|---|
| Gleam 1.19 | Un lenguaje con tipos que compila a Erlang y a JavaScript. La regla de "tres personas" se escribe una vez y vale en los dos lados. |
| Erlang/OTP 28 | Cada página abierta es un proceso liviano. Si uno se cae, el supervisor lo levanta y los demás no se enteran. |
| Lustre 5.8 | Interfaz con un solo estado y mensajes, que se prueba completa sin abrir un navegador. |
| DuckDB 2.0 | Lee archivos de más de 100 MB comprimidos con SQL, sin montar un servidor. |
| scikit-learn | Árboles pequeños con calibración. Bastan para una tabla y se entrenan en segundos. |
| PostgreSQL 18 | Un índice único y una transacción resuelven que nadie cuente dos veces. |
| Blender 5 | Frascos realistas que dicen el dato: cada uno está lleno hasta su porcentaje. |

## Modelo de datos

La base de avisos, el boletín y el camino de una compra al "75 de cada 100" están en [docs/modelo-datos.md](docs/modelo-datos.md), con diagramas y reglas.

## Ejecutar en local

### Con Docker

```bash
cp .env.example .env   # y cambia los dos valores
docker compose up --build
```

Abre http://localhost:8000. El servicio `muestra` carga avisos inventados y termina. En el Hospital de Muestra Capulí falta un aviso de paracetamol para confirmarlo: envíalo con otra ventana abierta y mira cómo aparece.

### Sin Docker

Necesitas [Gleam](https://gleam.run/getting-started/installing/) 1.19, Erlang/OTP 28, Node 22 o superior y un PostgreSQL.

```bash
cd web && npm ci && npm run dev          # solo la página, en http://localhost:5173

VITE_BOTICA_API=/ npm run build          # la página para el servidor
cd ../server && gleam run                # con las variables de la tabla de abajo
```

### El cálculo

```bash
pip install -e "forecast[dev]"
botica-forecast sample                   # rehace el boletín de muestra
botica-forecast download --years 2018..2026
botica-forecast build                    # boletín con compras reales
```

## Variables de entorno

| Variable | Para qué | Obligatoria |
|---|---|---|
| `POSTGRES_PASSWORD` | Contraseña de la base en Docker Compose | Con Docker |
| `BOTICA_SECRET` | Clave de las huellas de los avisos, de 32 caracteres o más | Sí |
| `BOTICA_DB_PASSWORD` | Contraseña de la base | Sin Docker |
| `BOTICA_DB_HOST`, `BOTICA_DB_PORT`, `BOTICA_DB_NAME`, `BOTICA_DB_USER`, `BOTICA_DB_SSL` | Conexión a PostgreSQL | No |
| `BOTICA_SITE` | Carpeta con la página construida y el boletín | No |
| `BOTICA_INTERFACE`, `PORT` | Dónde escucha el servidor; 127.0.0.1 y 8000 | No |
| `BOTICA_ALLOWED_ORIGIN` | Otra dirección de la página que puede leer y enviar avisos. No admite `*` | No |
| `BOTICA_TRUST_PROXY` | `true` solo detrás de un proxy propio | No |
| `VITE_BOTICA_API` | Al construir la página: `/` si la sirve el servidor, una dirección si está en otro lado, vacía si no hay servidor | No |

## API

| Ruta | Qué hace |
|---|---|
| `GET /api/v1/reports` | Conteos vigentes; se filtra con `hospital` y `medicine` |
| `POST /api/v1/reports` | Recibe un aviso y devuelve cómo quedó el conteo |
| `GET /api/v1/reports/stream` | Novedades en vivo, con Server-Sent Events |
| `GET /api/v1/reports.csv` | Datos abiertos: solo lo confirmado |
| `GET /health` | Estado del servidor y la base |

Especificación en [docs/openapi.yaml](docs/openapi.yaml) y peticiones de ejemplo en [docs/ejemplos.http](docs/ejemplos.http).

## Tests y cobertura

| Parte | Qué se prueba | Cobertura |
|---|---|---|
| `core` y `server` | Las reglas, en Erlang y en JavaScript. El servidor contra PostgreSQL real: veinte envíos a la vez desde una conexión, y un aviso que llega por la red a una página abierta. | 90 % |
| `web` | La página completa sin navegador, mensaje por mensaje. Después en Chromium, en computadora y teléfono: accesibilidad con axe, teclado, impresión y dos pantallas a la vez. | |
| `forecast` | Que el futuro no se cuele en el entrenamiento, que con compras al azar el cálculo no se publique, archivos con defectos y descargas a medias. | 97 % |

```bash
export BOTICA_TEST_DB_URL=...            # un PostgreSQL que se pueda vaciar
(cd core && gleam test && gleam test --target javascript)
(cd server && gleam test)
escript scripts/cobertura.escript 80 core server
(cd web && gleam test && npm run build && npm run e2e)
(cd forecast && pytest --cov)
```

### Cuánto acierta el cálculo

La pregunta es: esta compra ya va tarde, ¿seguirá sin llegar en tres meses? Compite contra una regla que cualquiera puede aplicar, contar los días de atraso, en años que no vio.

| Compras | Error de la regla | Error del cálculo | Ventaja | ¿Se publica? |
|---|---|---|---|---|
| Inventadas, con un patrón escondido | 0,2281 | 0,2218 | 2,8 % (de 1,5 a 3,9) | Sí |
| Inventadas, puro azar | 0,2245 | 0,2256 | −0,5 % (de −1,1 a 0,05) | No |
| Reales del SERCOP | Por medir | Por medir | Por medir | Solo si pasa |

El error es el de Brier: más bajo es mejor. La ventaja es pequeña y sirve para ordenar por dónde preguntar primero, no para asegurar que algo falta. Con compras reales lo mide el flujo [datos.yml](.github/workflows/datos.yml), que descarga más de 1 GB y deja el resultado en su resumen.

![Página "Cómo sabemos": el resultado del examen y la gráfica de lo que dijo el cálculo frente a lo que pasó](docs/img/examen.webp)

## Despliegue

- La página se publica en GitHub Pages después de cada CI en verde ([publicar.yml](.github/workflows/publicar.yml)).
- El boletín real se arma a mano desde la pestaña Actions ([datos.yml](.github/workflows/datos.yml)). Solo llega a la página si se marca `publicar`, para que alguien lo revise antes.
- El servidor es una imagen de Docker sin estado. Necesita PostgreSQL y HTTPS por delante. Con él en marcha, la variable `BOTICA_API` del repositorio conecta la página.

## Seguridad aplicada

- Los avisos no guardan IP, navegador ni identidad. La huella que evita contar dos veces es un HMAC distinto para cada medicina y se borra a los 21 días.
- Desde una misma conexión cuentan dos personas como mucho, así que nadie llega solo a las tres que hacen falta.
- Límite de envíos por dirección, cuerpos de hasta 2 KB, consultas con parámetros y política de contenido sin orígenes externos.
- El registro oculta el estado de los procesos que se caen, porque ahí Erlang escribiría la contraseña de la base.
- Contenedor sin root, de solo lectura y sin privilegios. gitleaks y Trivy en cada cambio.

Modelo de amenazas en [SECURITY.md](SECURITY.md).

## Decisiones técnicas

- **Nunca se inventa algo sobre un hospital real.** La muestra usa hospitales con nombre de fruta. Dos pruebas, una en Python y otra en Gleam, fallan si una compra inventada toca a uno verdadero.
- **"Ya tocaba", no "falta".** Una compra tarde no prueba que la bodega esté vacía. La página lo dice con esas palabras.
- **El cálculo tiene que ganarse su lugar.** Si no supera a la regla simple con el 95 % de confianza, la página lo esconde y explica por qué.
- **El intervalo se sortea por hospital.** Los casos de un mismo hospital se parecen, y contarlos como independientes haría ver al modelo mejor de lo que es.
- **Casilleros en lugar de un mapa.** Galápagos y Santo Domingo casi no se ven en un mapa. Aquí cada provincia ocupa lo mismo y queda cerca de sus vecinas.
- **Sin precios.** En los datos abiertos el mismo campo es precio por unidad o total, según el procedimiento. Mejor no usarlo que usarlo mal.
- **La página sirve con o sin servidor.** Se decide al construirla. En GitHub Pages no hay servidor: los avisos se quedan en el navegador y la página lo avisa.

## Roadmap

- [ ] Medir el cálculo con las compras reales y publicar el boletín
- [ ] Pedir al Ministerio, con la misma carta, el abastecimiento de todos los hospitales
- [ ] Sumar las compras corporativas de salud, que hoy salen a nombre de otra entidad
- [ ] Avisos por mensaje de voz, para quien no lee

## Fuentes de datos y licencias

- Código bajo licencia [MIT](LICENSE).
- Contratos: SERCOP, a través del [registro de Open Contracting Partnership](https://data.open-contracting.org/en/publication/110), licencia [CC BY 3.0 EC](https://creativecommons.org/licenses/by/3.0/ec/). botica los limpia, agrupa y resume.
- Abastecimiento: informes del Ministerio de Salud Pública citados por Primicias y Ecuador Chequea, con enlace a cada nota.
- Letras: Sofia Sans y, en los frascos, IM Fell Double Pica SC, ambas con licencia [SIL OFL 1.1](docs/licencias).
- botica no pertenece al Ministerio de Salud ni al IESS.

## Autor

**Diego Francisco Granda Zhingre**. [GitHub](https://github.com/DiegoFranciscoG) y [LinkedIn](https://www.linkedin.com/in/diego-francisco-g-61b793254/).
