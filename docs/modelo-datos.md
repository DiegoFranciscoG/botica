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
| Solo hospitales y medicinas de la lista | Claves foráneas; las tablas se llenan con el boletín al arrancar |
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

Lo escribe `forecast/` y lo leen la página y el servidor.

```mermaid
erDiagram
    INDEX ||--|{ PROVINCE : contiene
    INDEX ||--|{ HOSPITAL_ITEM : contiene
    INDEX ||--|{ MEDICINE_ITEM : contiene
    INDEX ||--|{ SOURCE : cita
    INDEX ||--|| MODEL : "rinde examen"
    PROVINCE ||--|{ HOSPITAL_ITEM : tiene
    HOSPITAL_ITEM ||--o{ READING : "cifra publicada"
    HOSPITAL_ITEM ||--o{ ENTRY : compra
    MEDICINE_ITEM ||--o{ ENTRY : "es comprada"
    INDEX {
        string kind "real o sample"
        date generated_on
        date purchases_to
        int horizon_days "90"
    }
    PROVINCE {
        string id PK
        float essential "porcentaje"
        float vital "porcentaje"
        int_int wide "columna y fila, mueble ancho"
        int_int tall "columna y fila, mueble alto"
    }
    HOSPITAL_ITEM {
        string id PK
        string network "MSP o IESS"
        bool sample "inventado"
        int tracked "parejas con compras"
        int late "compras atrasadas"
    }
    MEDICINE_ITEM {
        string id PK
        string form
        string strength
        int tracked
    }
    READING {
        string month
        int percent
    }
    ENTRY {
        date last_on "última compra"
        int every_days "cada cuánto compra"
        date due_on "cuándo tocaba"
        bool late
        int risk "de cada 100; vacío si no pasó el examen"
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

### De las compras al "75 de cada 100"

1. Se leen los procesos adjudicados de entidades de salud. Lo que no tiene fecha posible, cantidad o medicina reconocible se descarta y se cuenta.
2. Las compras de la misma medicina en el mismo hospital separadas por menos de 30 días son una sola.
3. Cada cuánto compra un hospital se calcula con sus propios intervalos y, si tiene pocos, con los de los demás hospitales para esa medicina.
4. Al cierre de cada trimestre se anota qué parejas ya debían comprar y si lo hicieron en los 90 días siguientes. Las columnas usan solo lo que se sabía ese día.
5. El modelo se entrena con los años anteriores y se examina con cada año siguiente. Compite contra una tabla que solo mira los días de atraso.
6. Se publica si cumple todo: gana con el 95 % de confianza sorteando hospitales completos, sus porcentajes se desvían menos de 5 puntos de lo que pasó, y hay al menos 400 casos de 15 hospitales.

## Catálogos

| Archivo | Filas | Origen |
|---|---|---|
| [`provinces.csv`](../catalogs/provinces.csv) | 24 | Primicias; las posiciones en el mueble son del proyecto |
| [`hospitals.csv`](../catalogs/hospitals.csv) | 40 | MSP, IESS, Primicias y Ecuador Chequea |
| [`medicines.csv`](../catalogs/medicines.csv) | 804 | Lista de productos del SERCOP, con `botica-forecast catalog` |
| [`sources.csv`](../catalogs/sources.csv) | 7 | Las fuentes que cita la página |
