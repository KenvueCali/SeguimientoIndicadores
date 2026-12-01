-- Consolidar en servidor los puntos de misiones aprobadas dentro del mes de negocio (America/Bogota).
-- Evita que cada usuario solo pueda sumar las misiones que su propia sesión conoce.

CREATE OR REPLACE FUNCTION public._ranking(p_mes text)
RETURNS TABLE(cedula text, nombre text, puntos bigint)
LANGUAGE sql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  SELECT u.cedula, u.nombre,
    COALESCE((
      SELECT SUM(i.puntos)
      FROM public.registros r
      JOIN public.indicadores i ON i.id = r.indicador_id
      WHERE r.cedula = u.cedula
        AND r.cumplido
        AND to_char(r.fecha, 'YYYY-MM') = p_mes
    ), 0)
    + COALESCE((
      SELECT SUM(p.puntos)
      FROM public.postulaciones p
      WHERE p.cedula = u.cedula
        AND p.estado = 'aprobada'
        AND p.mes = p_mes
    ), 0)
    + COALESCE((
      SELECT SUM(mi.puntos)
      FROM public.misiones_completadas mc
      JOIN public.misiones mi ON mi.id = mc.mision_id
      WHERE mc.cedula = u.cedula
        AND mc.estado = 'aprobada'
        AND to_char(mc.validada_en AT TIME ZONE 'America/Bogota', 'YYYY-MM') = p_mes
    ), 0)
  FROM public.usuarios u
  WHERE u.rol <> 'creador';
$function$;

CREATE OR REPLACE FUNCTION public._detalle(m text)
RETURNS json
LANGUAGE sql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
SELECT json_build_object(
  'mes', m,
  'fechas', (
    SELECT COALESCE(json_agg(q.f ORDER BY q.f), '[]'::json)
    FROM (SELECT DISTINCT fecha AS f FROM public.registros WHERE to_char(fecha, 'YYYY-MM') = m) q
  ),
  'indicadores', (
    SELECT COALESCE(json_agg(json_build_object('id', i.id, 'nombre', i.nombre, 'puntos', i.puntos) ORDER BY i.id), '[]'::json)
    FROM public.indicadores i
  ),
  'personas', (
    SELECT COALESCE(json_agg(p ORDER BY p.puntos DESC, p.nombre), '[]'::json)
    FROM (
      SELECT
        u.cedula,
        u.nombre,
        (SELECT ue.equipo FROM public.usuario_equipos ue WHERE ue.cedula = u.cedula) AS equipo,
        (
          COALESCE((
            SELECT SUM(i.puntos)
            FROM public.registros r
            JOIN public.indicadores i ON i.id = r.indicador_id
            WHERE r.cedula = u.cedula AND r.cumplido AND to_char(r.fecha, 'YYYY-MM') = m
          ), 0)
          + COALESCE((
            SELECT SUM(po.puntos)
            FROM public.postulaciones po
            WHERE po.cedula = u.cedula AND po.estado = 'aprobada' AND po.mes = m
          ), 0)
          + COALESCE((
            SELECT SUM(mi.puntos)
            FROM public.misiones_completadas mc
            JOIN public.misiones mi ON mi.id = mc.mision_id
            WHERE mc.cedula = u.cedula
              AND mc.estado = 'aprobada'
              AND to_char(mc.validada_en AT TIME ZONE 'America/Bogota', 'YYYY-MM') = m
          ), 0)
        )::int AS puntos,
        COALESCE((
          SELECT SUM(po.puntos)
          FROM public.postulaciones po
          WHERE po.cedula = u.cedula AND po.estado = 'aprobada' AND po.mes = m
        ), 0)::int AS pts_post,
        COALESCE((
          SELECT SUM(mi.puntos)
          FROM public.misiones_completadas mc
          JOIN public.misiones mi ON mi.id = mc.mision_id
          WHERE mc.cedula = u.cedula
            AND mc.estado = 'aprobada'
            AND to_char(mc.validada_en AT TIME ZONE 'America/Bogota', 'YYYY-MM') = m
        ), 0)::int AS pts_misiones,
        (
          SELECT COUNT(*)::int
          FROM public.misiones_completadas mc
          WHERE mc.cedula = u.cedula
            AND mc.estado = 'aprobada'
            AND to_char(mc.validada_en AT TIME ZONE 'America/Bogota', 'YYYY-MM') = m
        ) AS misiones_ok,
        (SELECT COUNT(*)::int FROM public.postulaciones po WHERE po.cedula = u.cedula AND po.mes = m AND po.estado = 'aprobada') AS aprobadas,
        (SELECT COUNT(*)::int FROM public.postulaciones po WHERE po.cedula = u.cedula AND po.mes = m AND po.estado = 'pendiente') AS pendientes,
        (SELECT COUNT(*)::int FROM public.postulaciones po WHERE po.cedula = u.cedula AND po.mes = m AND po.estado = 'feedback') AS con_feedback,
        (
          SELECT COALESCE(json_agg(json_build_object(
            'id', i.id,
            'nombre', i.nombre,
            'puntos', i.puntos,
            'dias_ok', (
              SELECT COUNT(*)::int FROM public.registros r
              WHERE r.cedula = u.cedula AND r.indicador_id = i.id AND r.cumplido AND to_char(r.fecha, 'YYYY-MM') = m
            ),
            'dias_total', (
              SELECT COUNT(*)::int FROM public.registros r
              WHERE r.cedula = u.cedula AND r.indicador_id = i.id AND to_char(r.fecha, 'YYYY-MM') = m
            )
          ) ORDER BY i.id), '[]'::json)
          FROM public.indicadores i
        ) AS por_indicador,
        (
          SELECT COALESCE(json_agg(json_build_object('fecha', x.fecha, 'ok', x.ok, 'total', x.total, 'pts', x.pts) ORDER BY x.fecha), '[]'::json)
          FROM (
            SELECT r.fecha,
              (COUNT(*) FILTER (WHERE r.cumplido))::int AS ok,
              COUNT(*)::int AS total,
              COALESCE(SUM(CASE WHEN r.cumplido THEN i.puntos END), 0)::int AS pts
            FROM public.registros r
            JOIN public.indicadores i ON i.id = r.indicador_id
            WHERE r.cedula = u.cedula AND to_char(r.fecha, 'YYYY-MM') = m
            GROUP BY r.fecha
          ) x
        ) AS dias
      FROM public.usuarios u
      WHERE u.rol <> 'creador'
    ) p
  )
);
$function$;


-- Mantener la misma zona horaria del negocio para el corte mensual de los RPC.
CREATE OR REPLACE FUNCTION public.admin_detalle(p_admin text)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
BEGIN
  PERFORM public._admin(p_admin);
  RETURN public._detalle(to_char(now() AT TIME ZONE 'America/Bogota', 'YYYY-MM'));
END;
$function$;

CREATE OR REPLACE FUNCTION public.mi_historial(p_ced text, p_clave text)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  m text := to_char(now() AT TIME ZONE 'America/Bogota', 'YYYY-MM');
  res json;
BEGIN
  PERFORM public._user(p_ced, p_clave);
  SELECT COALESCE(json_agg(d ORDER BY d.fecha DESC), '[]'::json) INTO res
  FROM (
    SELECT f.fecha,
      (
        SELECT COALESCE(SUM(i.puntos), 0)::int
        FROM public.registros r
        JOIN public.indicadores i ON i.id = r.indicador_id
        WHERE r.cedula = p_ced AND r.fecha = f.fecha AND r.cumplido
      ) AS puntos,
      (
        SELECT json_agg(json_build_object('nombre', i.nombre, 'puntos', i.puntos, 'cumplido', r.cumplido) ORDER BY i.id)
        FROM public.registros r
        JOIN public.indicadores i ON i.id = r.indicador_id
        WHERE r.cedula = p_ced AND r.fecha = f.fecha
      ) AS indicadores,
      (SELECT COUNT(*) FILTER (WHERE r.cumplido)::int FROM public.registros r WHERE r.fecha = f.fecha) AS eq_ok,
      (SELECT COUNT(*)::int FROM public.registros r WHERE r.fecha = f.fecha) AS eq_total,
      (
        SELECT COALESCE(json_agg(u.nombre ORDER BY u.nombre), '[]'::json)
        FROM public.usuarios u
        WHERE EXISTS (SELECT 1 FROM public.registros r WHERE r.cedula = u.cedula AND r.fecha = f.fecha)
          AND NOT EXISTS (SELECT 1 FROM public.registros r WHERE r.cedula = u.cedula AND r.fecha = f.fecha AND NOT r.cumplido)
      ) AS estrellas
    FROM (
      SELECT DISTINCT fecha
      FROM public.registros
      WHERE cedula = p_ced AND to_char(fecha, 'YYYY-MM') = m
    ) f
  ) d;
  RETURN json_build_object(
    'mes', m,
    'dias', res,
    'actualizado', (SELECT ultima_carga FROM public.config LIMIT 1),
    'hasta', (SELECT MAX(fecha) FROM public.registros)
  );
END;
$function$;
