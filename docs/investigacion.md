# Investigación

Fuentes consultadas el 24 de diciembre de 2026. La última columna dice qué se tomó de cada una.

## Abastecimiento

| Fuente | Publicada | Qué se tomó |
|---|---|---|
| [Lupa Media, abastecimiento por provincia](https://lupa.com.ec/explicativos/noboa-medicos-abastecimiento-medicinas/) | 23 sep 2026 | Porcentaje de medicinas vitales y esenciales de las 24 provincias, corte de junio de 2026, de un informe interno del Ministerio de Salud Pública (MSP). Promedio nacional: 40,1 % de las esenciales y 44,4 % de las vitales. |
| [Primicias, 22 hospitales](https://www.primicias.ec/sociedad/crisis-salud-hospitales-ministerio-desabastecimiento-emergencia-medicamentos-115190/) | 3 feb 2026 | Abastecimiento por hospital en septiembre y diciembre de 2025, de la Dirección Nacional de Abastecimiento del MSP. |
| [Primicias, cajas en stock](https://www.primicias.ec/sociedad/ecuador-hospitales-ministerio-salud-abastecimiento-medicamentos-insumos-108158/) | 29 oct 2025 | 822 cajas de paracetamol de 500 mg al 31 de agosto de 2025, con una necesidad de 4,3 millones. |
| [Primicias, compra centralizada](https://www.primicias.ec/sociedad/ecuador-ministerio-salud-iess-compra-centralizada-medicamentos-intentos-fallidos-114499/) | 23 ene 2026 | El Decreto 289 creó la adquisición por abastecimiento centralizado, solo para la red pública de salud. Contexto para buscar las compras de la matriz. Los contratos no dicen por qué un hospital dejó de comprar, y la página tampoco lo afirma. |
| [Ministerio de Salud, Hospital Vicente Corral Moscoso](https://www.salud.gob.ec/gobierno-nacional-fortalece-el-abastecimiento-de-medicamentos-en-el-hospital-vicente-corral-moscoso-de-cuenca/) | 8 ene 2026 | Ese hospital recibió 236.446 unidades por la compra centralizada que dispuso el Decreto 108. |
| [Ecuador Chequea, informes del MSP](https://ecuadorchequea.com/informes-msp-desabastecimiento-medicinas-contratos-sin-financiamiento/) | 23 feb 2026 | Hospitales de Alausí y Loja en diciembre de 2025, y el promedio nacional de 54,3 %. |
| [Edición Médica, Observatorio Nacional de Enfermedades Catastróficas](https://www.edicionmedica.ec/secciones/salud-publica/cdh-asegura-que-cuatro-de-cada-diez-medicamentos-planificados-no-estan-disponibles-para-los-pacientes-105262) | 21 ago 2026 | Contexto: el abastecimiento de la red pública pasó de 71 % a 59 % entre enero de 2025 y mayo de 2026. |

Se buscó una fuente oficial que un programa pudiera leer solo y no se encontró. La nota de Lupa Media
dice que el MSP "no mantiene un portal de datos abiertos con esta información". Por eso estas cifras
se transcriben a mano a `catalogs/`, se leen dos veces, y en la página cada una lleva su mes y su enlace.
No se presentan como actuales.

El IESS sí tiene un visor de medicamentos con actualización diaria, que citan sus propios documentos.
No se encontró una forma documentada de leerlo desde un programa, así que botica no lo usa.

## Contratos públicos

| Fuente | Qué se tomó |
|---|---|
| [Registro de Open Contracting Partnership, publicación 110](https://data.open-contracting.org/en/publication/110) | Procesos del SERCOP en formato OCDS desde 2015, un archivo por año, licencia CC BY 3.0 EC. Se renueva más o menos una vez al mes; la última vez, el 10 de noviembre de 2026. Advierte que los `id` de los ítems se repiten, que algunos compradores no están en `parties` y que hay fechas incoherentes. |
| [Órdenes de insulina de 2015 a 2024](https://github.com/andresalmeida/a-medias-no-cuenta), sacadas de los datos abiertos del SERCOP | Órdenes reales con las que se comprobó el lector: 7.016 de 7.016 reconocidas y 39 de los 40 hospitales del catálogo encontrados. No se incluyen en el repositorio. |
| [Estándar OCDS 1.1](https://standard.open-contracting.org/1.1/es/) | Significado de `buyer`, `awards`, `items` y `classification`. |
| Lista de productos del SERCOP con umbral de valor agregado ecuatoriano, corte del 29 de diciembre de 2025 | 857 códigos CPC de medicinas, de donde salen las 804 medicinas de `catalogs/medicines.csv` (nombre, forma y concentración). |

`unit.value.amount` significa precio por unidad o total del renglón según el procedimiento de compra.
botica no usa precios para no arrastrar esa ambigüedad.

Lo que enseñaron las órdenes reales y no dice la documentación:

- Las del catálogo electrónico no traen fecha de adjudicación. Vale la del proceso.
- Su código de medicina viene en `additionalClassifications`, con un punto: `35260.367686`.
- Muchas describen el producto solo con el nombre genérico. Si ese nombre tiene una sola presentación en la lista, se reconoce; si tiene varias, se muestra con el nombre a secas y no entra en los plazos.
- Una misma entidad cambia de nombre con los años. Lo que no cambia es su RUC.
- Desde 2024 muchas subastas anotan el renglón con el nombre del grupo, "Medicamentos para usos terapéuticos o profilácticos", y no con la medicina. El nombre queda, si acaso, en el título del proceso, y se busca ahí. Son menos de lo que parecía: en una muestra de 20 lotes de 2025 eran 5, y en la lectura completa solo 162 renglones se quedaron sin nombre. Otros 250, desde 2025, dicen "varios", un capítulo del cuadro nacional o "revisar especificaciones".
- Más de la mitad de los renglones que nombran una medicina de la lista no dicen la concentración. Muchos traen un código anterior, que empieza por 35250. Si el título de la orden la dice, se toma de ahí.
- La salud de la Armada y la de la Policía compran con nombres que no dicen "hospital". La [Dirección Nacional de Atención Integral en Salud](https://isspol.org.ec/wp-content/uploads/2025/06/14._informe_impacto_presupuestario_te_ho_se_es-signed0497640001746114402.pdf) es de la Policía Nacional.
- Los códigos que empiezan por 3529 son insumos y no medicinas, aunque el clasificador los ponga junto a ellas.
- En Latacunga y en Ambato hay dos hospitales generales, uno del Ministerio y otro del IESS. El RUC los separa: [0560005770001](https://salud.gob.ec/wp-content/uploads/2020/10/INFORME-FINAL-HOSPITAL-LATACUNGA.pdf) es el del Ministerio en Latacunga; [0560012550001](https://iess.gob.ec/documents/10162/25833327/INFORME+RENDICION+DE+CUENTAS+UNIDADES+MEDICAS+HOSPITAL+GENERAL+LATACUNGA) y [1865020860001](https://iess.gob.ec/documents/10162/22356701/INFORME+DE+RENDICION+DE+CUENTAS+HOSPITAL+GENERAL+AMBATO) son los del IESS.
- En esas órdenes, desde 2022 casi ningún hospital repite la compra de insulina por catálogo. "No consta otra compra" puede querer decir que ahora compra por otra vía.

### Los meses que faltan

A la copia del registro le faltan las órdenes de catálogo de 26 meses desde 2018:

| Año | Meses sin órdenes |
|---|---|
| 2018 | marzo |
| 2019 | febrero, marzo, abril |
| 2021 | junio, noviembre |
| 2022 | enero, abril, mayo, junio, agosto, octubre, noviembre, diciembre |
| 2023 | marzo, julio, noviembre, diciembre |
| 2024 | mayo, julio |
| 2025 | enero, abril, mayo, julio, octubre, diciembre |

El programa los busca en cada lectura: un mes falta si trae menos de la vigésima parte de las órdenes que sus
vecinos. Se comprobó de tres formas:

- Los números de orden saltan. Marzo de 2025 termina cerca de la 2.815.651 y junio empieza cerca de la
  2.861.775: hay unas 46.000 órdenes de por medio.
- [Otra descarga](https://github.com/Sacost586swag/verificador-descripciones-ia) del archivo de 2025, hecha el
  5 de diciembre de 2026, tampoco tiene órdenes de esos seis meses.
- La [extracción de insulina](https://github.com/andresalmeida/a-medias-no-cuenta), que salió de la API del
  SERCOP y no del registro, sí tiene órdenes en los 20 meses que faltan entre 2018 y 2024. Esa extracción
  termina en 2024.

Solo faltan las órdenes de catálogo: subastas sí hay, por lo menos en los meses de 2024 y 2025.

## Quién compra para la red del Ministerio

| Fuente | Qué se tomó |
|---|---|
| [El Mercurio, 27 may 2026](https://elmercurio.com.ec/?p=1258921) | El Decreto Ejecutivo 393 creó la Empresa Pública de Abastecimiento, Infraestructura y Logística en Salud, AIL E.P., para comprar y distribuir medicinas. |
| [Primicias, 15 oct 2026](https://www.primicias.ec/sociedad/asignacion-presupuesto-compra-medicamentos-empresa-publica-ail-ministerio-salud-135043/) | El Ministerio le asignó 17 millones de dólares para su primera compra, destinada a los establecimientos de su red. |

En el registro ya hay 35 renglones de medicinas a nombre de AIL E.P. hasta el 7 de noviembre de 2026. Desde
entonces, lo que compre la matriz ya no cuenta toda la historia: botica mira a las dos.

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
| La tabla de provincias que publicó la prensa copia bien el informe interno. | El informe original no es público. |
| Los promedios de Primicias (cerca de 45 %) y Ecuador Chequea (54,3 %) para diciembre de 2025 difieren porque miden conjuntos distintos de establecimientos. | Ninguno explica la diferencia. |
| La fecha de adjudicación marca el momento de la compra. | La entrega puede llegar semanas o meses después, y los datos no la traen. |
| Una compra dentro de los 30 días siguientes a otra es la misma, partida en dos. | Es una convención del proyecto, no una regla del SERCOP. |

## Qué se comprobó con datos reales y qué falta

- El 24 de diciembre de 2026 [`datos.yml`](../.github/workflows/datos.yml) descargó y leyó los nueve
  archivos de 2018 a 2026, unos 800 MB, en ocho minutos. Las compras llegaban al 7 de noviembre.
- La tercera lectura, el mismo día y con el lector corregido, revisó 582.891 renglones de productos
  farmacéuticos y reconoció 88.240 compras de 273 entidades. Otros 100.581 daban el nombre de la medicina sin
  la concentración, 4.768 no estaban en la lista, 62.985 no eran medicinas y 13.821 tenían una fecha imposible.
- El cálculo de riesgo dio examen con 66.619 casos de 279 entidades, sin los trimestres que tienen meses
  faltantes, y no se publicó. Le ganó a la regla simple por 18,4 % (error de Brier de 0,0592 contra 0,0725),
  pero en 94 de cada 100 casos la compra no llegó en 90 días, y sus porcentajes se apartan en promedio 8,8
  puntos de lo que después pasó.
- Siete órdenes de insulina glargina de la página, de siete hospitales, coinciden en número de proceso y fecha
  con [otra extracción](https://github.com/andresalmeida/a-medias-no-cuenta) de los mismos datos abiertos. El
  buscador del SERCOP no respondió, así que ninguna se comparó con el contrato firmado.
- 82 de 273 entidades tienen lista de lo que no han vuelto a comprar; con la lectura anterior eran 26 de 272.
  De las demás, 68 no tienen contratos en seis meses, 17 se atrasan en más de la mitad y 106 no tienen atrasos
  que mostrar. En 97 se ve además qué compró después el Ministerio.
- En el Hospital Vicente Corral Moscoso, de 105 medicinas atrasadas quedan 5; de las que compraba, 146 las
  compró después el Ministerio.
- En ninguna de esas 5 consta una compra posterior de la matriz. Con la lectura anterior se revisaron igual las 4
  del Homero Castanier Crespo y las de los dos hospitales de especialidades del IESS con más contratos: en
  ninguna constaba una compra posterior de la misma presentación.
- El lector nuevo se probó con 5.783 órdenes de catálogo de insulina, sin perder ninguna, y con el título real de 176
  subastas: encuentra la medicina en 97. Las otras 79 no la dicen o compran otra cosa, como bombas de insulina.
- Falta medir en GitHub cuántas concentraciones se recuperan del título y qué cambian las compras de AIL E.P.
