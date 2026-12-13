-- Más datos del año en curso para la presentación Anual. Solo agregados. Devuelve una fila con la columna j (JSON).
-- Clientes propios = usuarios de Lannis con suscripción alguna vez (sin estudios ni clientes de estudios).
-- Actuales = con suscripción viva hoy; ex = la cancelaron.
-- fac: [segmento (actual|ex|estudio|sin), importada (true/false), facturas, CUITs, monto en millones de pesos]
--      por fecha del comprobante en el año. Emitidas = desde Lannis y autorizadas por ARCA; importadas = traídas de ARCA u otra fuente.
-- gest: trámites con ARCA para clientes propios en el año:
--       {notif: [notificaciones, CUITs], constancias: [constancias, CUITs], veps: [VEPs, CUITs, VEPs pagados], vepsMes: [[mes, VEPs, CUITs]]}
-- recat: ciclos de recategorización de clientes propios, por mes de creación: [mes, casos, pidieron cambio, se quedan, sin respuesta]
-- recatSol: solicitudes de recategorización de clientes propios en el año: [pedidas, completadas]
-- altasAuto: altas de monotributo hechas por el flujo automático: [registros, alta hecha, con punto de venta, cerradas del todo, necesitan atención]
-- altasMono: clientes propios con inicio de monotributo en el año según su constancia de ARCA
-- integ: integraciones conectadas por clientes propios: [proveedor, usuarios que la conectaron alguna vez, siguen conectados]
-- refer: referidos del año: [registrados, convertidos]
-- encuestas: respuestas del BO con puntaje: [encuesta (despedida|nps|dia7|llamadas), puntaje, respuestas] (sin respuestas de prueba)
WITH loc AS (SELECT (now() AT TIME ZONE 'America/Argentina/Buenos_Aires') n),
y AS (SELECT date_trunc('year', n) y0 FROM loc),
uu AS (SELECT * FROM "User" WHERE "deletedAt" IS NULL AND cuit IS NOT NULL),
cl AS (SELECT DISTINCT ON (cuit) cuit, id, CASE WHEN "subscriptionStatus" IN ('active','past_due','trialing','paused') THEN 'actual' ELSE 'ex' END seg
  FROM uu WHERE "estudioId" IS NULL AND COALESCE("planKey",'')<>'estudio_client' AND "subscriptionStartedAt" IS NOT NULL
  ORDER BY cuit, ("subscriptionStatus" IN ('active','past_due','trialing','paused')) DESC, id),
es AS (SELECT DISTINCT cuit FROM uu WHERE ("estudioId" IS NOT NULL OR "planKey"='estudio_client') AND cuit NOT IN (SELECT cuit FROM cl)),
inv AS (SELECT i.cuit, COALESCE(i."isImported",false) OR i."importSource" IS NOT NULL imp, i."importeTotal"*COALESCE(NULLIF(i."cotizacionMoneda",0),1) m
  FROM "Invoice" i WHERE i."comprobanteFecha" >= (SELECT y0 FROM y) AND (i."importSource" IS NOT NULL OR COALESCE(i."isImported",false) OR i.estado='AUTORIZADA'))
SELECT json_build_object(
 'fac', (SELECT json_agg(json_build_array(seg, imp, n, c, m)) FROM (
    SELECT COALESCE(cl.seg, CASE WHEN es.cuit IS NOT NULL THEN 'estudio' ELSE 'sin' END) seg, inv.imp, count(*) n, count(DISTINCT inv.cuit) c, round(sum(inv.m)/1e6,1) m
    FROM inv LEFT JOIN cl ON cl.cuit=inv.cuit LEFT JOIN es ON es.cuit=inv.cuit GROUP BY 1,2) f),
 'gest', json_build_object(
    'notif', (SELECT json_build_array(count(*), count(DISTINCT n."cuitDestinatario")) FROM "FiscalNotification" n JOIN cl ON cl.cuit=n."cuitDestinatario" WHERE n."fechaPublicacion" >= (SELECT y0 FROM y)),
    'constancias', (SELECT json_build_array(count(*), count(DISTINCT c."taxpayerCuit")) FROM "ConstanciaDocumento" c JOIN cl ON cl.cuit=c."taxpayerCuit" WHERE c."createdAt" >= (SELECT y0 FROM y)),
    'veps', (SELECT json_build_array(count(*), count(DISTINCT v."taxpayerID"), count(*) FILTER (WHERE v."paidAt" IS NOT NULL OR v."reportedPaidAt" IS NOT NULL)) FROM "Vep" v JOIN cl ON cl.cuit=v."taxpayerID" WHERE v."createdAt" >= (SELECT y0 FROM y)),
    'vepsMes', (SELECT json_agg(json_build_array(m,n,c) ORDER BY m) FROM (SELECT to_char(v."createdAt" AT TIME ZONE 'UTC' AT TIME ZONE 'America/Argentina/Buenos_Aires','YYYY-MM') m, count(*) n, count(DISTINCT v."taxpayerID") c FROM "Vep" v JOIN cl ON cl.cuit=v."taxpayerID" WHERE v."createdAt" >= (SELECT y0 FROM y) GROUP BY 1) x)),
 'recat', (SELECT json_agg(json_build_array(m,n,ca,qu,si) ORDER BY m) FROM (SELECT to_char(r."createdAt" AT TIME ZONE 'UTC' AT TIME ZONE 'America/Argentina/Buenos_Aires','YYYY-MM') m, count(*) n,
    count(*) FILTER (WHERE r."userResponse"='change_requested') ca, count(*) FILTER (WHERE r."userResponse"='stays') qu, count(*) FILTER (WHERE r."userResponse"='unanswered') si
    FROM "RecategorizacionCase" r JOIN cl ON cl.cuit=r.cuit WHERE r."createdAt" >= (SELECT y0 FROM y) GROUP BY 1) x),
 'recatSol', (SELECT json_build_array(count(*), count(*) FILTER (WHERE r.status='completed')) FROM "RecategorizacionRequest" r JOIN cl ON cl.cuit=r.cuit WHERE r."createdAt" >= (SELECT y0 FROM y)),
 'altasAuto', (SELECT json_build_array(count(*), count(*) FILTER (WHERE a.steps->'alta'->>'status'='done' OR a.status='done'),
    count(*) FILTER (WHERE EXISTS (SELECT 1 FROM "SalesPoint" s WHERE s."taxpayerID"=a.cuit AND s."isActive" AND s."removedAt" IS NULL)),
    count(*) FILTER (WHERE a.status='done'), count(*) FILTER (WHERE a.status='needs_attention')) FROM "AltaProgress" a WHERE a."createdAt" >= (SELECT y0 FROM y)),
 'altasMono', (SELECT count(DISTINCT f."taxpayerCuit") FROM "ConstanciaFiscal" f JOIN cl ON cl.cuit=f."taxpayerCuit" WHERE f."fechaInicioMonotributo" >= (SELECT y0 FROM y)),
 'integ', (SELECT json_agg(json_build_array(p,n,v) ORDER BY n DESC) FROM (SELECT ui.provider p, count(DISTINCT ui."userId") n, count(DISTINCT ui."userId") FILTER (WHERE ui."disconnectedAt" IS NULL AND COALESCE(ui.status,'')<>'disconnected') v
    FROM "UserIntegration" ui JOIN uu ON uu.id=ui."userId" WHERE uu."estudioId" IS NULL GROUP BY 1) x),
 'refer', (SELECT json_build_array(count(*), count(*) FILTER (WHERE r."convertedAt" IS NOT NULL)) FROM "Referral" r WHERE r."createdAt" >= (SELECT y0 FROM y)),
 'encuestas', (SELECT json_agg(json_build_array(k,s,n)) FROM (
    SELECT CASE WHEN e.name ~* 'despedida' THEN 'despedida' WHEN e.name ~* 'd[ií]a 7' THEN 'dia7' WHEN e.name ~* 'llamada' THEN 'llamadas' ELSE 'nps' END k,
      COALESCE(r.answers->>'en_una_escala_del_0_al_10_que_tan_probable_es_que_recomiendes_lannis_a_un_familiar_o_amigo', r.answers->>'puntaje', r.answers->>'como_calificarias_la_llamada')::int s, count(*) n
    FROM "EncuestaResponse" r JOIN "Encuesta" e ON e.id=r."encuestaId"
    WHERE r."submittedAt" >= (SELECT y0 FROM y) AND e.name ~* '(NPS|llamada)'
      AND COALESCE(r.answers->>'ingresa_tu_email','') !~* '(@test\.com|@lannis\.app|@example\.com)'
      AND COALESCE(r.answers->>'por_que_decidiste_dejar_de_usar_lannis','') !~* '^test|testeando'
    GROUP BY 1,2) x WHERE s IS NOT NULL)
) j
