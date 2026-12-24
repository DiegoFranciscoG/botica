# Política de seguridad

## Reportar una vulnerabilidad
No abras un issue público. Escríbeme por GitHub (perfil DiegoFranciscoG) con los pasos para
reproducir el problema. Respondo en un máximo de 7 días.

## Modelo de amenazas

| Riesgo | Cómo se reduce |
|---|---|
| Que se sepa qué medicina busca alguien | No se guarda IP, navegador ni nada que diga quién es. La huella que evita contar dos veces no se puede relacionar entre medicinas y se borra a los 21 días |
| Alguien llena la página de avisos falsos | Hacen falta tres personas distintas, desde una misma conexión cuentan dos, y cada dirección tiene seis avisos seguidos y luego uno cada diez minutos |
| Que se use para acusar a un hospital sin pruebas | Cada dato dice de quién es. Las compras inventadas de la muestra van solo a hospitales inventados, y hay una prueba que lo vigila |
| Un cálculo que se equivoca | Solo se publica si pasa un examen con años que no vio. La página muestra cuánto falla |
| Que se lleven los datos de la carta | La carta se arma en el navegador y no se envía. Una prueba comprueba que no sale ninguna petición |
| La contraseña de la base en los registros | Cuando un proceso se cae, Erlang escribe su estado, contraseña incluida. Un filtro lo reemplaza por el motivo |
| Falsificar la dirección con `X-Forwarded-For` | Solo se lee con `BOTICA_TRUST_PROXY=true`, y se toma el último salto, que escribe el proxy |

## Lo que no cubre
- Alguien con muchas conexiones distintas puede inventar avisos. Tres personas es un filtro, no una prueba.
- Quien administre el servidor ve pasar las direcciones IP mientras atiende cada petición, aunque no se guarden.
- El freno de avisos vive en memoria: se reinicia con el servidor y no se comparte entre varios.

## Prácticas aplicadas
- Secretos solo por variables de entorno. Sin clave o con una corta, el servidor no arranca.
- Consultas con parámetros, cuerpos de hasta 2 KB y política de contenido sin orígenes externos.
- Contenedor sin root, de solo lectura y sin privilegios. gitleaks y Trivy en cada cambio.
