# botica

Qué medicinas compran los hospitales públicos del Ecuador, cuáles no han vuelto a comprar y cómo pedir explicaciones por escrito cuando no te las dan. Con contratos públicos que se leen solos cada semana.

[![CI](https://github.com/DiegoFranciscoG/botica/actions/workflows/ci.yml/badge.svg)](https://github.com/DiegoFranciscoG/botica/actions/workflows/ci.yml)
![Gleam](https://img.shields.io/badge/Gleam-1.19-FFAFF3)
![Erlang/OTP](https://img.shields.io/badge/Erlang%2FOTP-28-A90533)
![Lustre](https://img.shields.io/badge/Lustre-5.8-292D3E)
![Python](https://img.shields.io/badge/Python-3.12+-3776AB)
![DuckDB](https://img.shields.io/badge/DuckDB-2.0-FFF000)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-18-4169E1)
![Licencia](https://img.shields.io/badge/licencia-MIT-blue)

**Demo:** [diegofranciscog.github.io/botica](https://diegofranciscog.github.io/botica/). No necesita cuenta. Arriba de cada página dice hasta qué día llegan las compras y cuándo se revisaron. Esa copia no tiene servidor: lo que anotas se queda en tu navegador.

![Portada: una percha de botica con frascos de porcelana y un hueco con el titular "Aquí iba el paracetamol"](docs/img/portada.webp)

![El mueble de las provincias: 24 casilleros con frascos llenos hasta donde llega el abastecimiento de cada una](docs/img/mueble.webp)

![En el teléfono: la portada, el mueble, un hospital con sus dos mediciones y la visita que se anota como una frase](docs/img/telefono.webp)

## Problema que resuelve

- El 31 de agosto de 2025 el Ministerio de Salud tenía 822 cajas de paracetamol de 500 mg y necesitaba 4,3 millones.
- En junio de 2026 tenía el 40,1 % de las medicinas esenciales y el 44,4 % de las vitales. Solo Pastaza pasaba de la mitad en esenciales.
- El Ministerio no publica su abastecimiento en datos abiertos. Las cifras salen por la prensa, cada varios meses.
- A quien no le dan su medicina le dicen "no hay" y se va sin saber si la compraron, cuándo ni a quién reclamar.

Fuentes, fechas y supuestos en [docs/investigacion.md](docs/investigacion.md).

## Funcionalidades

- **Quién compró tu medicina.** Buscas una de las 804 de la lista oficial y ves qué hospitales la compraron hace poco, cuántas unidades, qué día y con qué número de proceso.
- **Qué no ha vuelto a comprar.** De los contratos anteriores sale cada cuánto compra un hospital cada medicina y desde cuándo está pasado de fecha. Si dejó de firmar contratos propios, la página dice eso y no señala ninguna.
- **Qué compró el Ministerio para ese hospital.** En la red del Ministerio de Salud, la página pone al lado lo que el hospital dejó de comprar y lo que después compró la matriz: cuánto, qué día y con qué proceso. Lo que no ha comprado ninguno de los dos sale aparte.
- **Pedir explicaciones.** Arma la carta de acceso a la información pública con lo que ya se sabe: tus visitas, la última compra, la del Ministerio y el abastecimiento publicado. Si compró el Ministerio, pregunta cuánto le tocó a ese hospital. El hospital tiene diez días para contestar. Lo que escribes no sale del navegador.
- **Anotar tu visita.** Una frase con huecos: a qué farmacia fuiste, a pedir qué y qué pasó. Queda en tu navegador, entra en la carta y se puede borrar.
- **El mueble.** Un mapa de 24 casilleros, uno por provincia, con el abastecimiento de medicinas vitales y esenciales.
- **Se actualiza solo.** Cada lunes un programa busca contratos nuevos, los lee y rehace la página. Si falla, se queda la última lectura buena y se abre una incidencia.
- **Con servidor, la gente se avisa.** El repositorio trae uno: lo que cuentan tres personas distintas aparece en vivo en todas las páginas abiertas, caduca a las tres semanas y se descarga en CSV. No pide nombre, cédula ni teléfono.

![La carta para pedir explicaciones por escrito, con la hoja al lado](docs/img/carta.webp)

![Anotar una visita: una sola frase con huecos para el hospital, la medicina, lo que pasó y el día](docs/img/avisar.webp)

![Un hospital del Ministerio: qué medicinas de las que compraba las compró después el Ministerio, y cuáles no ha vuelto a comprar ninguno de los dos](docs/img/hospital.webp)

Esa lista es del Hospital Vicente Corral Moscoso, con contratos reales leídos el 24 de diciembre de 2026. Cambia con cada lectura: la de hoy está en la [demo](https://diegofranciscog.github.io/botica/).

Cada dato dice de quién es, con su color en toda la página: azul lo oficial, café lo que calcula botica y, con servidor, rosado lo que cuenta la gente.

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

    reloj["Cada lunes<br/>GitHub Actions o Docker"]
    boletin["Boletín<br/>archivos JSON"]

    subgraph gleam["Gleam"]
        core["core<br/>reglas compartidas"]
        web["web: Lustre<br/>compila a JavaScript"]
        server["server: Wisp y Mist<br/>corre en Erlang"]
        core --- web
        core --- server
    end

    bd[("PostgreSQL<br/>avisos sin identidad")]

    reloj --> lee
    sercop --> lee
    prensa -- "catalogs/" --> modelo
    modelo --> boletin
    boletin --> web
    boletin --> server
    web -. "aviso, si hay servidor" .-> server --- bd
    server -- "novedades en vivo (SSE)" --> web
```

| Carpeta | Qué contiene |
|---|---|
| [`core/`](core) | Fechas, formato del boletín, reglas de los avisos, búsqueda y carta. El mismo código corre en el servidor (Erlang) y en la página (JavaScript). |
| [`server/`](server) | API de avisos, novedades en vivo y migraciones, bajo un supervisor de OTP. |
| [`web/`](web) | La página en Lustre. Funciona con o sin servidor. |
| [`forecast/`](forecast) | Descarga y lee los contratos, calcula cada cuánto compra cada hospital, examina el modelo y decide si el boletín nuevo es de fiar. |
| [`catalogs/`](catalogs) | Provincias, hospitales, medicinas y fuentes, en CSV. |
| [`art/`](art) | La percha y los frascos, modelados con Blender desde Python. |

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

La base de avisos, el boletín y el camino de un contrato a "no la ha vuelto a comprar" están en [docs/modelo-datos.md](docs/modelo-datos.md), con diagramas y reglas.

## Ejecutar en local

### Con Docker

```bash
cp .env.example .env   # y cambia los dos valores
docker compose up --build
```

Abre http://localhost:8000. El servicio `boletin` descarga los contratos públicos, unos 800 MB la primera vez, y repite cada semana; el servidor toma el boletín nuevo sin reiniciarse. Para probar con menos, pon `BOTICA_SINCE=2025` en `.env`.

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
botica-forecast update                   # descarga lo nuevo y rehace el boletín si salió bien
botica-forecast update --since 2025      # lo mismo con menos historia
git restore web/public/bulletin          # volver al boletín base, sin compras
```

## Variables de entorno

| Variable | Para qué | Obligatoria |
|---|---|---|
| `POSTGRES_PASSWORD` | Contraseña de la base en Docker Compose | Con Docker |
| `BOTICA_SINCE` | Primer año de compras que lee Docker Compose; 2018 | No |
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
| `core` y `server` | Las reglas, en Erlang y en JavaScript. El servidor contra PostgreSQL real: veinte envíos a la vez desde una conexión, un aviso que llega por la red a una página abierta y un boletín nuevo que entra sin reiniciar. | 90 % |
| `web` | La página completa sin navegador, mensaje por mensaje. Después en Chromium, en computadora y teléfono: accesibilidad con axe, teclado, impresión y dos pantallas a la vez. | |
| `forecast` | Que el futuro no se cuele en el entrenamiento, que con compras al azar el cálculo no se publique, archivos con defectos, descargas a medias y que una lectura sospechosa no reemplace a una buena. | 97 % |

```bash
export BOTICA_TEST_DB_URL=...            # un PostgreSQL que se pueda vaciar
(cd core && gleam test && gleam test --target javascript)
(cd server && gleam test)
escript scripts/cobertura.escript 80 core server
(cd forecast && pytest --cov && python tests/ejemplo.py /tmp/boletin)
(cd web && gleam test && npm run build && BOTICA_BOLETIN=/tmp/boletin npm run e2e)
```

Las compras inventadas existen solo dentro de las pruebas, en [`forecast/tests/ejemplo.py`](forecast/tests/ejemplo.py).

### Cuánto acierta el cálculo

La pregunta es: esta compra ya va tarde, ¿seguirá sin llegar en tres meses? Compite contra una regla que cualquiera puede aplicar, contar los días de atraso, en años que no vio.

| Compras reales | Casos | Error de la regla | Error del cálculo | ¿Se publica? |
|---|---|---|---|---|
| Todas las medicinas, de 2018 al 7 de noviembre de 2026 | 66.619 de 279 entidades | 0,0725 | 0,0592 | No |
| Solo insulina, de 2015 a 2024 | 3.935 de 321 entidades | 0,0470 | 0,0343 | No |

El error es el de Brier: más bajo es mejor. En los dos casos el cálculo gana y aun así no se publica: en 94 y 97 de cada 100 la compra siguió sin llegar, y decirlo una por una no agrega nada. De ahí salieron dos condiciones nuevas del examen: la regla compite también hecha solo con lo más reciente, y el resultado tiene que variar de un caso a otro.

Con todas las medicinas hay otra razón: sus porcentajes se apartan en promedio 8,8 puntos de lo que después pasó. Los trimestres con meses que le faltan a la fuente quedan fuera del examen.

El examen se repite con cada lectura y su resultado sale en la página "Cómo sabemos". Si no pasa, la página enseña las compras y los plazos, sin probabilidades.

## Despliegue

- La página se publica en GitHub Pages después de cada CI en verde ([publicar.yml](.github/workflows/publicar.yml)).
- Cada lunes [datos.yml](.github/workflows/datos.yml) busca contratos nuevos, rehace el boletín y vuelve a publicar la página. También corre al cambiar los catálogos y se puede lanzar a mano desde Actions.
- Una lectura se rechaza si trae la mitad de compras que la anterior, si llega a una fecha más vieja o si la página no la puede leer. Entonces se queda la anterior y se abre una incidencia, que se cierra sola cuando vuelve a salir bien.
- El servidor es una imagen de Docker sin estado. Necesita PostgreSQL y HTTPS por delante. Con él en marcha, la variable `BOTICA_API` del repositorio conecta la página.

## Seguridad aplicada

- Los avisos no guardan IP, navegador ni identidad. La huella que evita contar dos veces es un HMAC distinto para cada medicina y se borra a los 21 días.
- Desde una misma conexión cuentan dos personas como mucho, así que nadie llega solo a las tres que hacen falta.
- Límite de envíos por dirección, cuerpos de hasta 2 KB, consultas con parámetros y política de contenido sin orígenes externos.
- El registro oculta el estado de los procesos que se caen, porque ahí Erlang escribiría la contraseña de la base.
- Contenedor sin root, de solo lectura y sin privilegios. gitleaks y Trivy en cada cambio.

Modelo de amenazas en [SECURITY.md](SECURITY.md).

## Decisiones técnicas

- **Nada inventado a la vista.** Antes de la primera lectura la página dice que todavía no hay compras. Una prueba falla si el boletín del repositorio trae alguna.
- **Lo que no se reconoce no se adivina.** Más de la mitad de los renglones que nombran una medicina de la lista no dicen la concentración. Se muestran con el nombre a secas y cuentan como compra, pero no entran en los plazos ni en el examen.
- **"No ha vuelto a comprar", no "falta".** Una compra tarde no prueba que la bodega esté vacía. La página lo dice con esas palabras.
- **No se culpa a quien cambió de forma de comprar.** La primera lectura real señalaba unas 110 medicinas atrasadas en un hospital cuya última compra reconocida era de más de un año antes. No era el hospital: a la fuente le faltaban meses enteros, y casi todo lo demás lo había comprado el Ministerio. Con seis meses sin contratos propios, o con más de la mitad de sus medicinas atrasadas a la vez, la lista se retira.
- **Un hueco en los datos no es un atraso.** La copia pública de los contratos no trae las órdenes de catálogo de 26 meses desde 2018; el último es diciembre de 2025. El programa los detecta solo, los publica en la página y cuenta el plazo desde que termina el último.
- **La medicina puede estar en el título.** Hay subastas que anotan "medicamentos para usos terapéuticos" en el renglón y órdenes que no dicen la concentración. Las dos cosas se buscan en el título del proceso. Si tampoco está, se cuenta como contrato que no dice de qué es.
- **El cálculo tiene que ganarse su lugar.** Si no supera a la regla simple con el 95 % de confianza, la página lo esconde y explica por qué.
- **El intervalo se sortea por hospital.** Los casos de un mismo hospital se parecen, y contarlos como independientes haría ver al modelo mejor de lo que es.
- **Casilleros en lugar de un mapa.** Galápagos y Santo Domingo casi no se ven en un mapa. Aquí cada provincia ocupa lo mismo y queda cerca de sus vecinas.
- **Sin precios.** En los datos abiertos el mismo campo es precio por unidad o total, según el procedimiento. Mejor no usarlo que usarlo mal.
- **La página sirve con o sin servidor.** Se decide al construirla, y los textos cambian: sin servidor no habla de avisos compartidos, porque no los hay.

## Roadmap

- [ ] Revisar `unplaced.json`, lo que cada lectura no pudo ubicar, y sumar los nombres que falten
- [ ] Completar los meses que faltan con la API del SERCOP
- [ ] Pedir al Ministerio, con la misma carta, el abastecimiento de todos los hospitales
- [ ] Leer el visor de medicamentos del IESS, si abre sus datos
- [ ] Avisos por mensaje de voz, para quien no lee

## Fuentes de datos y licencias

- Código bajo licencia [MIT](LICENSE).
- Contratos: SERCOP, a través del [registro de Open Contracting Partnership](https://data.open-contracting.org/en/publication/110), licencia [CC BY 3.0 EC](https://creativecommons.org/licenses/by/3.0/ec/). botica los limpia, agrupa y resume.
- Abastecimiento: informes del Ministerio de Salud Pública publicados por Lupa Media, Primicias y Ecuador Chequea, con enlace a cada nota.
- Letras: Sofia Sans y, en los frascos, IM Fell Double Pica SC, ambas con licencia [SIL OFL 1.1](docs/licencias).
- botica no pertenece al Ministerio de Salud ni al IESS.

## Autor

**Diego Francisco Granda Zhingre**. [GitHub](https://github.com/DiegoFranciscoG) y [LinkedIn](https://www.linkedin.com/in/diego-francisco-g-61b793254/).
