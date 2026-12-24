# Modelo de datos

botica guarda dos cosas distintas en dos lugares distintos: el **boletín**, que se arma con datos
públicos y son archivos, y los **avisos** de la gente, que viven en PostgreSQL.

## Avisos (PostgreSQL)

```mermaid
erDiagram
    HOSPITAL ||--o{ REPORT : "en"
    MEDICINE ||--o{ REPORT : "sobre"
    HOSPITAL {
        text id PK "a-z, 0-9 y guion"
        text name
    }
    MEDICINE {
        text id PK "a-z, 0-9 y guion"
        text name
    }
    REPORT {
        bigint id PK
        text hospital_id FK
        text medicine_id FK
        text outcome "missing, partial o found"
        date visited_on
        bytea reporter_key "32 bytes; se borra a los 21 días"
        bytea origin_key "32 bytes; se borra a los 21 días"
        date created_on
    }
    SCHEMA_MIGRATION {
        text name PK
        timestamptz applied_at
    }
```

| Regla | Dónde se cumple |
|---|---|
| Una persona cuenta una vez por hospital y medicina; si vuelve a avisar, corrige lo anterior | Índice único `(hospital_id, medicine_id, reporter_key)` y `on conflict` |
| Desde una misma conexión cuentan dos personas como mucho | `store.save`, dentro de una transacción con turno por pareja |
| Solo hospitales y medicinas de la lista | Claves foráneas; las tablas se llenan con el boletín al arrancar y cada vez que llega uno nuevo |
| La visita fue hoy o en los últimos 14 días | `botica_core/report.check_visit`, en la página y en el servidor |
| Un aviso cuenta 21 días desde la visita | Consulta `tallies` |
| Con menos de tres personas no se dice qué contaron, solo cuántas faltan | `botica_core/report.tally` |

### Qué no se guarda

Nombre, cédula, teléfono, correo, IP, navegador ni ubicación. Las huellas son
`HMAC-SHA256(clave del servidor, red + navegador + hospital + medicina)`. Como incluyen el hospital y la
medicina, las de una misma persona en dos medicinas no se pueden relacionar. Con IPv6 se usa la red de
64 bits, porque los teléfonos cambian el resto cuando quieren.

Las migraciones están en [`server/priv/migrations`](../server/priv/migrations). El servidor aplica al
arrancar las que falten, cada una en su transacción.

## Boletín (archivos JSON)

Lo escribe `forecast/` y lo leen la página y el servidor. Hay dos clases: el `base`, que viene en el
repositorio y solo trae catálogos y cifras oficiales, y el `real`, que suma las compras públicas.

```mermaid
erDiagram
    INDEX ||--|{ PROVINCE : contiene
    INDEX ||--|{ HOSPITAL_ITEM : contiene
    INDEX ||--|{ MEDICINE_ITEM : contiene
    INDEX ||--|{ SOURCE : cita
    INDEX ||--o{ BOUGHT : "lo más nuevo"
    INDEX ||--o| MODEL : "rinde examen"
    PROVINCE ||--|{ HOSPITAL_ITEM : tiene
    HOSPITAL_ITEM ||--o{ READING : "cifra publicada"
    HOSPITAL_ITEM ||--o{ ENTRY : compra
    MEDICINE_ITEM ||--o{ ENTRY : "es comprada"
    INDEX {
        string kind "base o real"
        date generated_on
        date checked_on "última revisión de la fuente"
        date purchases_to "vacía en el base"
        json reading "renglones leídos y descartados"
        json files "huella de cada archivo leído"
        json orders "órdenes de catálogo de cada mes en la fuente"
        json gaps "meses que le faltan a la fuente"
        json central "quién compra para la red del Ministerio: la matriz y AIL E.P."
        int horizon_days "90"
    }
    PROVINCE {
        string id PK
        float essential "porcentaje"
        float vital "porcentaje"
        int_int wide "columna y fila, mueble ancho"
        int_int tall "columna y fila, mueble alto"
        string month "mes de la cifra"
        string source FK
    }
    HOSPITAL_ITEM {
        string id PK "del catálogo, o el RUC de la entidad"
        string network "MSP, IESS, Armada, Policía Nacional o vacío si no consta"
        int tracked "parejas con compras"
        int late "compras atrasadas que se muestran"
        date last_on "último contrato de medicinas"
        string habit "holds, central, quiet o changed"
        int usual "medicinas que compraba seguido"
        int overdue "de esas, cuántas pasaron su plazo"
        int covered "cuántas compró después el Ministerio"
        int unnamed "contratos del último año que no dicen la medicina"
        date unnamed_on "el último de esos"
    }
    MEDICINE_ITEM {
        string id PK
        string form
        string strength
        string generic "el nombre a secas"
        int tracked
    }
    READING {
        string month
        int percent
    }
    ENTRY {
        date last_on "última compra"
        int units "vacía si el contrato no la detalla"
        string process "número en el SERCOP"
        int purchases
        int every_days "cada cuánto compra; vacío con menos de tres compras"
        date due_on "cuándo tocaba"
        bool late
        int risk "de cada 100; vacío si no pasó el examen"
        bool unclear "el contrato no dice la concentración"
        json central "compra posterior para su red: fecha, unidades, proceso y quién"
    }
    BOUGHT {
        string hospital FK
        string medicine FK
        date bought_on
        int units
        string process
    }
    MODEL {
        bool published
        float brier_model
        float brier_rule
        float skill_low
        float skill_high
        float calibration_error
    }
    SOURCE {
        string id PK
        string url
        date published_on
    }
```

| Archivo | Contenido |
|---|---|
| `index.json` | Provincias, hospitales, medicinas, fuentes y resultado del examen |
| `hospitals/<id>.json` | Compras de ese hospital, de la más preocupante a la menos |
| `medicines/<id>.json` | Las mismas compras, vistas desde la medicina |
| `unplaced.json` | Lo más repetido entre lo que no se pudo ubicar, por motivo. Sirve para mejorar el lector |

### De los contratos a "no la ha vuelto a comprar"

1. Se leen los procesos adjudicados de entidades de salud. La medicina se busca, en este orden, en el código oficial, en la descripción del renglón y, si el renglón solo dice "medicamentos", en la descripción del proceso. Los insumos (código 3529) y lo que no es medicina se apartan. Lo que no tiene fecha posible, cantidad o medicina reconocible se descarta y se cuenta.
2. Las compras de la misma medicina en el mismo hospital separadas por menos de 30 días son una sola.
3. Cada cuánto compra un hospital se calcula con sus propios intervalos y, si tiene pocos, con los de los demás hospitales para esa medicina.
4. Al cierre de cada trimestre se anota qué parejas ya debían comprar y si lo hicieron en los 90 días siguientes. Las columnas usan solo lo que se sabía ese día.
5. El modelo se entrena con los años anteriores y se examina con cada año siguiente. Compite contra una tabla que solo mira los días de atraso.
6. Compite también contra esa tabla hecha solo con el último año, por si las costumbres cambiaron, y vale la que mejor lo haga.
7. Se publica si cumple todo: gana con el 95 % de confianza sorteando hospitales completos, sus porcentajes se desvían menos de 5 puntos de lo que pasó, hay al menos 400 casos de 15 hospitales y entre 10 y 90 de cada 100 siguieron sin compra. Si no, la página muestra las compras y los plazos sin probabilidades.

Una pareja sin compras en 900 días sale de las listas: lo más probable es que ese hospital ya no compre
esa medicina por contrato propio.

A la fuente le faltan meses enteros de órdenes de catálogo. Un mes se da por faltante si tiene menos de la
vigésima parte de las órdenes que tienen los de alrededor y esos pasan de 500. El plazo de cada medicina
corre desde su última compra o desde el fin del último mes faltante, lo que sea más tarde.

En los hospitales, distritos y zonas del Ministerio de Salud (`network` = `MSP`) se cruza además lo que
compraron la matriz, RUC 1760001120001, y AIL E.P., la empresa pública que se creó en mayo de 2026 para
abastecer a esa red. Si alguna compró la misma medicina después que el hospital, no cuenta como atrasada y se
muestra esa compra. El contrato no dice a qué hospital llegó, y la página tampoco lo afirma.

Tampoco se dice que a un hospital le tocaba comprar en tres casos:

| Caso | Cómo se reconoce | Qué se muestra |
|---|---|---|
| Dejó de comprar por su cuenta (`quiet`) | Ningún contrato de medicinas en 180 días, y no es de la red del Ministerio | Desde cuándo no tiene contratos propios |
| Cambió su forma de comprar (`changed`) | Al menos 10 medicinas de compra repetida y más de la mitad atrasadas | Cuántas de cuántas, sin nombrarlas |
| Compró la misma medicina sin decir la concentración | Un contrato más nuevo que da solo el nombre | Esa compra, con el nombre a secas |

Un hospital del Ministerio sin contratos propios (`central`) sí conserva su lista, porque se sabe qué
compraron la matriz y AIL E.P.

En las subastas la cantidad "1" suele ser el lote completo. Ahí la página dice "sin cantidad detallada".
Los 180 días, las 10 medicinas y la mitad son decisiones del proyecto, no reglas del SERCOP.

### Cuándo un boletín nuevo reemplaza al anterior

| Revisión | Si no se cumple |
|---|---|
| El archivo del año en curso o los catálogos cambiaron | Solo se anota la fecha de revisión |
| Hay al menos 2.000 renglones de 30 entidades | Se rechaza |
| Hay al menos la mitad de los renglones de la vez pasada | Se rechaza |
| Las compras llegan a la misma fecha o a una posterior | Se rechaza |
| Todos los archivos se leen con los decodificadores de la página | Se rechaza |

## Catálogos

| Archivo | Filas | Origen |
|---|---|---|
| [`provinces.csv`](../catalogs/provinces.csv) | 24 | Lupa Media; las posiciones en el mueble son del proyecto |
| [`hospitals.csv`](../catalogs/hospitals.csv) | 40 | MSP, IESS, Primicias y Ecuador Chequea |
| [`medicines.csv`](../catalogs/medicines.csv) | 804 | Lista de productos del SERCOP, con `botica-forecast catalog` |
| [`other_names.csv`](../catalogs/other_names.csv) | 2 | Otros nombres con que los contratos llaman a la insulina |
| [`sources.csv`](../catalogs/sources.csv) | 8 | Las fuentes que cita la página |
