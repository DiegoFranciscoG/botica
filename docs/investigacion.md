# Investigación

Fuentes consultadas el 24 de diciembre de 2026. La última columna dice qué se tomó de cada una.

## Abastecimiento

| Fuente | Publicada | Qué se tomó |
|---|---|---|
| [Primicias, medicinas por dirección provincial](https://www.primicias.ec/sociedad/noboa-salud-desabastecimiento-hospitales-ministros-turnos-medicinas-122788/) | 20 may 2026 | Porcentaje de medicinas vitales y esenciales de las 24 provincias, corte de febrero de 2026. Cita las matrices de monitoreo del Ministerio de Salud Pública (MSP). |
| [Primicias, 22 hospitales](https://www.primicias.ec/sociedad/crisis-salud-hospitales-ministerio-desabastecimiento-emergencia-medicamentos-115190/) | 3 feb 2026 | Abastecimiento por hospital en septiembre y diciembre de 2025, de la Dirección Nacional de Abastecimiento del MSP. |
| [Primicias, cajas en stock](https://www.primicias.ec/sociedad/ecuador-hospitales-ministerio-salud-abastecimiento-medicamentos-insumos-108158/) | 29 oct 2025 | 822 cajas de paracetamol de 500 mg al 31 de agosto de 2025, con una necesidad de 4,3 millones. |
| [Ecuador Chequea, informes del MSP](https://ecuadorchequea.com/informes-msp-desabastecimiento-medicinas-contratos-sin-financiamiento/) | 23 feb 2026 | Hospitales de Alausí y Loja en diciembre de 2025, y el promedio nacional de 54,3 %. |
| [Edición Médica, Observatorio Nacional de Enfermedades Catastróficas](https://www.edicionmedica.ec/secciones/salud-publica/cdh-asegura-que-cuatro-de-cada-diez-medicamentos-planificados-no-estan-disponibles-para-los-pacientes-105262) | 21 ago 2026 | Contexto: el abastecimiento de la red pública pasó de 71 % a 59 % entre enero de 2025 y mayo de 2026. |

El MSP no mantiene una página donde consultar el abastecimiento de cada hospital. Por eso las cifras
llegan por la prensa y cada una lleva su fecha y su enlace. Las tablas se transcribieron a
`catalogs/` y se leyeron dos veces para comprobar que coinciden.

## Contratos públicos

| Fuente | Qué se tomó |
|---|---|
| [Registro de Open Contracting Partnership, publicación 110](https://data.open-contracting.org/en/publication/110) | Procesos del SERCOP en formato OCDS desde 2015, un archivo por año, licencia CC BY 3.0 EC. Advierte que los `id` de los ítems se repiten, que algunos compradores no están en `parties` y que hay fechas incoherentes. |
| [Estándar OCDS 1.1](https://standard.open-contracting.org/1.1/es/) | Significado de `buyer`, `awards`, `items` y `classification`. |
| Lista de productos del SERCOP con umbral de valor agregado ecuatoriano, corte del 29 de diciembre de 2025 | 857 códigos CPC de medicinas, de donde salen las 804 medicinas de `catalogs/medicines.csv` (nombre, forma y concentración). |

`unit.value.amount` significa precio por unidad o total del renglón según el procedimiento de compra.
botica no usa precios para no arrastrar esa ambigüedad.

## Hospitales

| Fuente | Qué se tomó |
|---|---|
| MSP, anexo de distribución de establecimientos (2026) y lista de hospitales a nivel nacional (2013) | Nombres oficiales, cantón y provincia. |
| IESS, lista de unidades médicas | Nombres de los tres hospitales de especialidades del IESS. |

## Derecho a preguntar

| Fuente | Qué se tomó |
|---|---|
| [Ley Orgánica de Transparencia y Acceso a la Información Pública](https://www.gob.ec/sites/default/files/regulations/2026-07/LOTAIP-05-01-2026.pdf), R.O. 2.º supl. 245, 7 feb 2023 | Art. 7: no hay que justificar el pedido. Art. 32: qué debe llevar. Art. 34: diez días para responder, más cinco. Art. 41: reclamo ante la Defensoría del Pueblo. |
| [Ley Orgánica de Salud](https://www.igualdadgenero.gob.ec/wp-content/uploads/2022/10/LEY-ORGANICA-DE-SALUD-LOS.pdf), art. 6, 9 y 154 | El Estado garantiza el acceso y la disponibilidad de medicamentos. |
| Acuerdo Ministerial 00003-2025, R.O. 121, 2.º supl., 10 sep 2025 | Manual del MSP sobre suministro de medicamentos: consumo promedio mensual, stock de seguridad y tiempo de reposición. |

## Predicción de faltantes

| Fuente | Qué se tomó |
|---|---|
| Pall, R., Gauthier, Y., Auer, S. y Mowaswes, W. (2023). *Predicting drug shortages using pharmacy data and machine learning.* Health Care Management Science, 26, 395–411. [doi:10.1007/s10729-022-09627-y](https://doi.org/10.1007/s10729-022-09627-y) | Con datos de farmacias de Canadá, un mes antes, el modelo acertó la clase en 69 % de los casos y detectó 59 % de los faltantes de mayor impacto. Da una idea de lo que se puede esperar, con datos mucho mejores que los de aquí. |
| Brier, G. W. (1950). *Verification of forecasts expressed in terms of probability.* Monthly Weather Review, 78(1), 1–3 | La medida de error que decide si el cálculo se publica. |

## Teléfonos

| Fuente | Qué se tomó |
|---|---|
| [Ministerio de Salud Pública, línea 171](https://www.salud.gob.ec/comunicado-habilitada-linea-gratuita-171-para-agendamiento-de-citas-medicas-y-otros-servicios/) | La línea gratuita 171 agenda citas. El pie de la página la nombra, junto al 911 para emergencias. |

## Lo que ya existe

- [farmapreciosec.com](https://farmapreciosec.com) compara precios de farmacias privadas. No cubre hospitales públicos.
- El IESS abrió en 2021 un formulario de quejas por falta de medicinas. No publicaba lo que recibía.

## SUPUESTOS

Lo que no se pudo comprobar en una fuente oficial. Conviene revisarlo antes de usar botica en serio.

| Supuesto | Por qué importa |
|---|---|
| "Abastecimiento" es la parte de las medicinas que un establecimiento debe tener y sí tiene. | El manual del MSP no define el término y las notas de prensa tampoco. |
| Las cifras por provincia son de la dirección provincial del MSP. No incluyen al IESS, a las Fuerzas Armadas ni a la Policía. | La nota habla del Ministerio; no lo dice de forma expresa. |
| El gráfico de provincias refleja bien el documento original. | El medio indica que lo generó con una herramienta automática a partir del documento. |
| Los promedios de Primicias (cerca de 45 %) y Ecuador Chequea (54,3 %) para diciembre de 2025 difieren porque miden conjuntos distintos de establecimientos. | Ninguno explica la diferencia. |
| La fecha de adjudicación marca el momento de la compra. | La entrega puede llegar semanas o meses después, y los datos no la traen. |
| Una compra dentro de los 30 días siguientes a otra es la misma, partida en dos. | Es una convención del proyecto, no una regla del SERCOP. |

## Qué falta comprobar con datos reales

Los archivos del registro pesan más de 1 GB. El cálculo se probó con compras inventadas que copian su
formato y sus defectos. El acierto con compras reales lo mide el flujo
[`datos.yml`](../.github/workflows/datos.yml) y queda escrito en su resumen. Hasta entonces, el número
que muestra la página es el de la muestra y lo dice.
