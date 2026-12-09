-- Resumen del año en curso, mes a mes desde el 1 de enero (hora de Argentina). Devuelve una fila con la columna j (JSON).
-- Solo agregados: para la presentación Anual del dashboard.
-- anio: año en curso
-- fact: [mes YYYY-MM, clientes activos al cierre, {canal: [facturas, clientes que facturaron]}, clientes únicos que facturaron]
--       (mismo criterio que facturacion.sql: emitidas desde Lannis y autorizadas por ARCA, sin importadas)
-- factAnio: [facturas del año, clientes únicos que facturaron en el año, clientes únicos que facturaron por WhatsApp]
-- veps: [mes, VEPs generados, contribuyentes con VEP]
-- vepsAnio: [VEPs del año, contribuyentes únicos]
-- ddjj: cumplimiento por mes de vencimiento (mismo universo y criterio que ddjj_estado.sql):
--       [mes, vencen en el mes, presentadas, presentadas en término, vencidas sin presentar, por vencer, días de anticipación promedio]
-- ddjjFam: DDJJ que llegaron a presentada (o más) en cada mes, por impuesto: [mes, impuesto, cantidad]
-- ddjjAnio: [DDJJ presentadas en el año, clientes distintos con alguna DDJJ presentada]
-- clientes: [mes, nuevas suscripciones de clientes propios, cancelaciones] (según el BO; el número oficial de suscripciones es el del Scoreboard)
WITH loc AS (SELECT (now() AT TIME ZONE 'America/Argentina/Buenos_Aires') n),
y AS (SELECT date_trunc('year', n) y0, n FROM loc),
mo AS (SELECT generate_series((SELECT y0 FROM y), date_trunc('month',(SELECT n FROM y)), interval '1 month') p),
inv AS (
  SELECT COALESCE(source,'otro') src, cuit, ("createdAt" AT TIME ZONE 'UTC' AT TIME ZONE 'America/Argentina/Buenos_Aires') t
  FROM "Invoice" WHERE "importSource" IS NULL AND estado='AUTORIZADA' AND "createdAt" >= (SELECT y0 FROM y) - interval '1 day'
), invy AS (SELECT * FROM inv WHERE t >= (SELECT y0 FROM y)),
u AS (
  SELECT ("subscriptionStartedAt" AT TIME ZONE 'UTC' AT TIME ZONE 'America/Argentina/Buenos_Aires') s, ("subscriptionCanceledAt" AT TIME ZONE 'UTC' AT TIME ZONE 'America/Argentina/Buenos_Aires') c
  FROM "User" WHERE "deletedAt" IS NULL AND "subscriptionStartedAt" IS NOT NULL AND "estudioId" IS NULL AND COALESCE("planKey",'')<>'estudio_client'
), ev AS (
  SELECT "createdAt" AT TIME ZONE 'UTC' AT TIME ZONE 'America/Argentina/Buenos_Aires' t, "taxpayerID"::text tp FROM "Vep"
  WHERE "createdAt" >= (SELECT y0 FROM y) - interval '1 day'
), evy AS (SELECT * FROM ev WHERE t >= (SELECT y0 FROM y)),
ob AS (
  SELECT t.id, t.status s, t."presentationExpirationDate" pv, t."userCuit" cuit,
    CASE WHEN t."taxId"=30 THEN 'IVA' WHEN t."taxId" IN (10,11) THEN 'Ganancias' WHEN t."taxId"=180 THEN 'Bienes Personales' WHEN t."taxId"=217 THEN 'SICORE' WHEN t."taxId"=301 THEN 'F.931' WHEN tx.name ~* '(IIBB|II BB|INGRESOS BRUTOS)' THEN 'IIBB' ELSE initcap(tx.name) END fam
  FROM "TaxObligation" t JOIN "Tax" tx ON tx.id=t."taxId"
  JOIN LATERAL (SELECT * FROM "User" uu WHERE uu.cuit=t."userCuit" AND uu."deletedAt" IS NULL ORDER BY uu.id LIMIT 1) u ON true
  WHERE t."taxId" NOT IN (20,308,9100,9101) AND u."estudioId" IS NULL AND COALESCE(u."planKey",'free') NOT IN ('free','estudio_client')
    AND u."subscriptionStatus" IS NOT NULL AND tx."isEnabled"
), lst AS (
  SELECT ob.*, ob.s IN ('PRESENTADA','PENDIENTE_PAGO','PAGO_INFORMADO','PAGADA','COMPLETADA') pres,
    (SELECT min(a."createdAt") FROM "ObligationAuditLog" a WHERE a."obligationId"=ob.id AND a."toStatus" IN ('PRESENTADA','PENDIENTE_PAGO','PAGO_INFORMADO','PAGADA','COMPLETADA') AND a.action<>'obligation_created')
      AT TIME ZONE 'UTC' AT TIME ZONE 'America/Argentina/Buenos_Aires' fp
  FROM ob
)
SELECT json_build_object(
 'anio', (SELECT extract(year FROM y0)::int FROM y),
 'fact', (SELECT json_agg(json_build_array(to_char(p,'YYYY-MM'),
     (SELECT count(*) FROM u WHERE u.s < LEAST(p+interval '1 month',(SELECT n FROM loc)) AND (u.c IS NULL OR u.c >= LEAST(p+interval '1 month',(SELECT n FROM loc)))),
     (SELECT json_object_agg(src, json_build_array(n,cl)) FROM (SELECT src,count(*) n,count(DISTINCT cuit) cl FROM invy WHERE t>=p AND t<p+interval '1 month' GROUP BY src) x),
     (SELECT count(DISTINCT cuit) FROM invy WHERE t>=p AND t<p+interval '1 month')) ORDER BY p) FROM mo),
 'factAnio', (SELECT json_build_array(count(*), count(DISTINCT cuit), count(DISTINCT cuit) FILTER (WHERE src='varys')) FROM invy),
 'veps', (SELECT json_agg(json_build_array(m,v,c) ORDER BY m) FROM (SELECT to_char(t,'YYYY-MM') m, count(*) v, count(DISTINCT tp) c FROM evy GROUP BY 1) x),
 'vepsAnio', (SELECT json_build_array(count(*), count(DISTINCT tp)) FROM evy),
 'ddjj', (SELECT json_agg(json_build_array(mes,n,p,pt,venc,pv,dias) ORDER BY mes) FROM (
    SELECT to_char(pv,'YYYY-MM') mes, count(*) n, count(*) FILTER (WHERE pres) p,
     count(*) FILTER (WHERE pres AND fp IS NOT NULL AND fp::date <= pv::date) pt,
     count(*) FILTER (WHERE NOT pres AND pv::date < (SELECT n FROM loc)::date) venc,
     count(*) FILTER (WHERE NOT pres AND pv::date >= (SELECT n FROM loc)::date) pv,
     round(avg(pv::date - fp::date) FILTER (WHERE pres AND fp IS NOT NULL)::numeric,1) dias
    FROM lst WHERE pv >= (SELECT y0 FROM y) AND pv < date_trunc('month',(SELECT n FROM loc)) + interval '1 month' GROUP BY 1) m),
 'ddjjFam', (SELECT json_agg(json_build_array(mes,fam,n) ORDER BY mes,fam) FROM (
    SELECT to_char(fp,'YYYY-MM') mes, fam, count(*) n FROM lst WHERE pres AND fp >= (SELECT y0 FROM y) GROUP BY 1,2) f),
 'ddjjAnio', (SELECT json_build_array(count(*), count(DISTINCT cuit)) FROM lst WHERE pres AND fp >= (SELECT y0 FROM y)),
 'clientes', (SELECT json_agg(json_build_array(to_char(p,'YYYY-MM'),
     (SELECT count(*) FROM u WHERE u.s >= p AND u.s < p+interval '1 month'),
     (SELECT count(*) FROM u WHERE u.c >= p AND u.c < p+interval '1 month')) ORDER BY p) FROM mo)
) j
