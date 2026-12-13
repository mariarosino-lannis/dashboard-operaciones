# Datos del BO de Lannis (campañas y DDJJ)

El dashboard lee `data/bo.json`. Ese archivo lo genera una tarea programada de Claude que consulta el BO
por el MCP de Lannis (solo lectura) y lo sube a este repo. El navegador no habla con el BO ni con el MCP.

## Qué hay en `data/bo.json`

Solo agregados: conteos por campaña, por impuesto, por segmento y por persona del equipo.
**Nunca** CUITs, emails ni nombres de clientes (el repo es público).

- `campanias`: embudo por template (enviados → entregados → abiertos → clics → registros / suscripciones)
  y serie diaria. La conversión se mide cruzando destinatario con cuentas de Lannis dentro de la ventana
  de `campanias.json` (14 días por defecto).
- `facturacion`: facturas emitidas desde Lannis por canal (WhatsApp con IA, app web, MCP, integraciones…) y
  cuántos clientes facturaron por cada uno, por semana, por quincena calendario (1 al 15 y 16 a fin de mes) y por mes, más los clientes activos al cierre de cada
  período (para "consultas por cliente activo"). Sin facturas importadas.
- `ddjj`: estado actual, avance por período fiscal, evolución semanal reconstruida desde el historial de
  cambios, movimientos por quién los hizo y actividad del equipo. `historial` guarda una foto semanal de
  vencidas y abiertas (eso no se puede reconstruir hacia atrás).

- `servicios`: VEPs generados y facturas con problemas al emitirse (por semana, quincena y mes), ciclos de recategorización y
  días promedio por etapa de las DDJJ presentadas en cada mes. Va en la slide "Servicios del mes" del Mensual.
- `ddjj.presentadasDia` / `ddjj.movesDia`: presentadas y cambios de estado del equipo por día, para que la slide de DDJJ
  cuente exactamente la semana, la quincena o el mes que se presenta.
- `ddjj.meses`: cumplimiento por mes de vencimiento (vencen, presentadas, en término, vencidas, por vencer, días de anticipación).
- `anual` (consulta `anual.sql`): el año en curso mes a mes desde el 1 de enero: facturas por canal y clientes activos al
  cierre, VEPs, cumplimiento de DDJJ por mes de vencimiento, DDJJ presentadas por impuesto, altas y bajas de clientes propios,
  y los totales del año. Es para la pestaña **Anual**. Si un lunes la consulta no corre, `build.py` mantiene la anterior.

## Atribución de conversiones

Si una persona recibió varias campañas, su cuenta nueva o suscripción cuenta para UNA sola: la del último mail que abrió o
en el que hizo clic antes de convertir (si no abrió ninguno, la del último envío). Las encuestas no compiten. En listas
externas, quienes se suscriben son parte de las cuentas nuevas: no se suman. `funnel` y `daily` traen además la columna
"personas que convirtieron" (cada una contada una vez).

## Universo de DDJJ

Obligaciones de clientes propios de Lannis: sin clientes de estudios (`estudio_client`) ni cuentas free,
y sin Monotributo, Autónomos ni anticipos (son pagos, no DDJJ que trabaje el equipo).
Tampoco cuentas que nunca se suscribieron (`subscriptionStatus` vacío). Solo impuestos habilitados en el BO
(`Tax.isEnabled`), igual que el tablero de DDJJ del BO: por ejemplo, el IIBB Convenio Multilateral viejo (id 9001) está
deshabilitado y sus obligaciones no se cuentan.

## Cómo actualizar a mano

```bash
python3 scripts/bo/build.py render      # escribe scripts/bo/out/*.sql
# correr cada scripts/bo/out/<nombre>.sql con run_readonly_query (MCP de Lannis)
# y guardar el resultado (columna j) en scripts/bo/out/<nombre>.json
python3 scripts/bo/build.py build       # escribe data/bo.json
git add data/bo.json && git commit -m "Actualizar datos del BO" && git push
```

## Clics por enlace

`clics.sql` lee la tabla `EmailClick` del BO (existe desde el 13/11/2026) y agrupa los clics de cada campaña por
destino. El enlace exacto incluye el email y un token del destinatario (por ejemplo el de darse de baja), así que
**nunca** se usa completo: se guarda solo dominio + ruta, con ids largos tapados, y el enlace de baja como `BAJA`.
`build.py` rechaza cualquier destino que tenga `@`, `%40`, `?` o `=`.

## Análisis escrito de campañas

La actualización de los lunes escribe 3 a 6 puntos sobre las campañas de la semana anterior
(`analisis.semanal`) y, el primer lunes de cada mes, un análisis más completo del mes anterior
(`analisis.mensual`). Aparecen en la slide "Campañas de email" del Weekly / Mensual y arriba de la
pestaña Campañas. Se guarda el historial de los últimos 12 de cada tipo. `build.py` rechaza cualquier
punto que tenga algo parecido a un email, un CUIT o un teléfono.

El último lunes de diciembre la actualización escribe además el análisis del año (`analisis.anual`, clave `YYYY`):
6 a 8 puntos sobre atención, facturación, DDJJ, campañas y contenidos. Va en la slide "Lo que nos dejó el año" de la
pestaña Anual.

## Sumar o sacar campañas

Editar `scripts/bo/campanias.json`. Cada grupo es una campaña y cada template, un segmento.
Grupo `tipo: puntual` = envío manual o tanda (slide propia mientras dura la ventana de conversión);
`tipo: continua` = flujo automático diario (va en la slide "Campañas de email" con los envíos del período).
`conversion: false` = no se mide conversión (encuestas).
Template `tipo: externa` = lista de no usuarios (convierte si se registra o se suscribe);
`tipo: cuentas` = usuarios existentes (convierte si se suscribe).

## Vencimientos de DDJJ: corte a fin de mes

"Sin presentar", "vencidas" y "vencen este mes" cuentan solo lo que vence hasta el último día del mes en curso
(hora argentina). Lo que ya está generado pero vence el mes que viene (el período en curso) no es trabajo del mes:
se cuenta aparte (columna 9 de `snapshot`, "vencen en <mes>"). Una obligación que vence hoy todavía no está vencida.

## DDJJ cargadas a mano

Para clientes que no están en el BO, la pestaña DDJJ tiene una sección "Cargadas a mano" que guarda en la tabla
`ddjj_manual` de Supabase (no en este repo). Se suman a la pestaña y a la slide de DDJJ del Weekly / Mensual
(en la slide solo los totales). No entran en el avance semana a semana ni en la foto semanal del historial.

## Calendario de contenidos

La actualización de los lunes baja la colección `posts` del artifact "Calendario de contenidos Lannis"
(https://claude.ai/artifact/N2FfHKxAJvsB2jWVmdU1VS) con ArtifactData (`out_dir` = `scripts/bo/out/contenidos`).
`build.py` guarda en `data/bo.json` → `contenidos` solo fecha, hora, tipo, estado, redes, formato, campaña, título y
segmento de las difusiones (nunca owners, notas, links ni quién lo cargó), desde hace ~6 meses en adelante, y cuántas
ideas hay sin fecha. Va en la slide "Contenidos: qué salió y qué viene" del Weekly y el Mensual.
Ojo: los títulos de lo planificado quedan legibles en este repo público (decisión tomada el 27/11/2026).

## Semana, quincena o mes

El tipo de presentación lo decide el export de Respond que se sube (hasta 10 días = semana, 11 a 20 = quincena, más = mes).
Los datos del BO están para los tres tipos, así que no hace falta avisar nada ni subir el export antes de la actualización:
la quincena se cruza con la quincena calendario (1 al 15 o 16 a fin de mes) que ocupa la mayor parte del export.
El análisis escrito tiene `semanal`, `quincenal` (clave `YYYY-MM-1` o `YYYY-MM-2`) y `mensual`.

## Presentación Anual

La pestaña **Anual** arma el resumen del año para la reunión del último lunes de diciembre, con el mismo formato PPT que
Weekly y Mensual: el año en números, consultas mes a mes (de los períodos cargados en el dashboard: el export mensual
si está, si no la suma de quincenas o semanas de ese mes), clientes y facturación, DDJJ / VEPs / recategorizaciones,
asesorías y DDJJ por mail, costo de la IA, facturas emitidas e importadas por tipo de cliente, gestiones con ARCA e
integraciones, encuestas (NPS y motivos de baja), campañas de email, contenidos publicados y el análisis del año. Los hitos y lo que viene se cargan a mano abajo de las
slides (se guardan en el navegador). Los números de suscripciones y MRR oficiales son los del Scoreboard.

### Consultas del año (export de Littlefinger)

La slide "Consultas mes a mes" del Anual puede usar el export anual de Littlefinger en vez de los períodos de Weekly y
Mensual: en la pestaña Anual, "Cargar export anual" con conversaciones y mensajes del 1/1 a hoy. Se procesa mes a mes en
el navegador y se guardan solo totales por mes en la tabla `anual_consultas` de Supabase (una fila por año; el SQL para
crearla aparece en la pestaña si falta). No toca `weekly_reports` ni `message_reports`. Consultas reales = el cliente
escribió al menos un mensaje, sin "Otros - test", sin notificaciones al mail y sin las conversaciones que abrió el equipo.
Desde septiembre de 2026 todo se atiende en Littlefinger (`LF_DESDE` en index.html).

### Más datos del año

- `queries/anual2.sql` (opcional, como `anual.sql`): facturas emitidas e importadas por tipo de cliente, notificaciones,
  constancias, VEPs y recategorizaciones de clientes propios, altas de monotributo, integraciones, referidos y los puntajes
  de las encuestas del BO. Va a `anual2` en `data/bo.json`.
- `data/anual-AAAA.json` (a mano, una vez por año): lo que no está en el BO, solo totales. Asesorías (calendario de
  contador@lannis.app), hilos de DDJJ por mail, costo de la IA (vista de Uso de Littlefinger), los puntajes de Typeform
  hasta julio de 2026 y los motivos de baja agrupados. Si el archivo no está, esas slides no aparecen.
