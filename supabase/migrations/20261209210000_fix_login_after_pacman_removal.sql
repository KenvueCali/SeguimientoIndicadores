-- Corrige el ingreso y el panel administrativo tras retirar Pac-Man.
-- El ranking y el detalle de puntos ya no deben consultar tablas del juego eliminado.

CREATE OR REPLACE FUNCTION public._ranking(p_mes text)
RETURNS TABLE(cedula text, nombre text, puntos bigint)
LANGUAGE sql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  SELECT u.cedula,u.nombre,
    coalesce((SELECT sum(i.puntos) FROM public.registros r JOIN public.indicadores i ON i.id=r.indicador_id WHERE r.cedula=u.cedula AND r.cumplido AND to_char(r.fecha,'YYYY-MM')=p_mes),0)
    +coalesce((SELECT sum(p.puntos) FROM public.postulaciones p WHERE p.cedula=u.cedula AND p.estado='aprobada' AND p.mes=p_mes),0)
    +coalesce((SELECT sum(mi.puntos) FROM public.misiones_completadas mc JOIN public.misiones mi ON mi.id=mc.mision_id WHERE mc.cedula=u.cedula AND mc.estado='aprobada' AND to_char(mc.validada_en AT TIME ZONE 'America/Bogota','YYYY-MM')=p_mes),0)
    +coalesce((SELECT sum(sr.puntos) FROM public.sala_juegos_recompensas sr WHERE sr.cedula=u.cedula AND sr.mes=p_mes),0)
    +coalesce((SELECT sum(bf.puntos) FROM public.sala_juegos_bonos_finalizacion bf WHERE bf.cedula=u.cedula AND to_char(bf.otorgado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=p_mes),0)
    +coalesce((SELECT sum(mr.puntos) FROM public.mecanografia_recompensas mr WHERE mr.cedula=u.cedula AND mr.mes=p_mes),0)
    +coalesce((SELECT sum(ap.puntos) FROM public.ajustes_puntos_admin ap WHERE ap.cedula=u.cedula AND ap.mes=p_mes),0)
    +coalesce((SELECT sum(rc.puntos) FROM public.rompecabezas_completados rc WHERE rc.cedula=u.cedula AND to_char(rc.completado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=p_mes),0)
  FROM public.usuarios u WHERE u.rol<>'creador';
$function$;

CREATE OR REPLACE FUNCTION public._detalle(m text)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  base json;
  fuentes json;
  movimientos json;
BEGIN
  base := public._detalle_base(m);

  SELECT coalesce(json_agg(json_build_object(
    'cedula',u.cedula,'nombre',u.nombre,
    'pts_sala_juegos',coalesce((SELECT sum(sr.puntos) FROM public.sala_juegos_recompensas sr WHERE sr.cedula=u.cedula AND sr.mes=m),0),
    'pts_bonos_finalizacion',coalesce((SELECT sum(bf.puntos) FROM public.sala_juegos_bonos_finalizacion bf WHERE bf.cedula=u.cedula AND to_char(bf.otorgado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m),0),
    'pts_mecanografia',coalesce((SELECT sum(mr.puntos) FROM public.mecanografia_recompensas mr WHERE mr.cedula=u.cedula AND mr.mes=m),0),
    'pts_ajustes_admin',coalesce((SELECT sum(ap.puntos) FROM public.ajustes_puntos_admin ap WHERE ap.cedula=u.cedula AND ap.mes=m),0),
    'pts_rompecabezas',coalesce((SELECT sum(rc.puntos) FROM public.rompecabezas_completados rc WHERE rc.cedula=u.cedula AND to_char(rc.completado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m),0)
  ) ORDER BY u.nombre),'[]'::json)
  INTO fuentes
  FROM public.usuarios u WHERE u.rol<>'creador';

  SELECT coalesce(json_agg(json_build_object(
    'cedula',x.cedula,'nombre',x.nombre,'fuente',x.fuente,'concepto',x.concepto,
    'puntos',x.puntos,'fecha',x.fecha,'detalle',x.detalle
  ) ORDER BY x.fecha DESC),'[]'::json)
  INTO movimientos
  FROM (
    SELECT u.cedula,u.nombre,'Indicadores'::text fuente,i.nombre::text concepto,i.puntos::int puntos,
      r.fecha::timestamptz fecha,'Cumplimiento del indicador'::text detalle
    FROM public.registros r JOIN public.usuarios u ON u.cedula=r.cedula JOIN public.indicadores i ON i.id=r.indicador_id
    WHERE r.cumplido AND to_char(r.fecha,'YYYY-MM')=m
    UNION ALL
    SELECT u.cedula,u.nombre,'Atenciones increíbles',coalesce(nullif(po.numero_caso,''),'Atención aprobada'),
      po.puntos,po.creada,coalesce(po.descripcion,'Caso aprobado')
    FROM public.postulaciones po JOIN public.usuarios u ON u.cedula=po.cedula
    WHERE po.estado='aprobada' AND po.mes=m
    UNION ALL
    SELECT u.cedula,u.nombre,'Misiones',coalesce(mi.titulo,mi.nombre,'Misión aprobada'),
      mi.puntos,mc.validada_en,'Validada: '||coalesce(mi.descripcion,'')
    FROM public.misiones_completadas mc JOIN public.usuarios u ON u.cedula=mc.cedula JOIN public.misiones mi ON mi.id=mc.mision_id
    WHERE mc.estado='aprobada' AND to_char(mc.validada_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m
    UNION ALL
    SELECT u.cedula,u.nombre,'Sala de juegos','Recompensa de partida',
      sr.puntos,sr.creada_en,'Partida: '||sr.partida_id::text
    FROM public.sala_juegos_recompensas sr JOIN public.usuarios u ON u.cedula=sr.cedula
    WHERE sr.mes=m
    UNION ALL
    SELECT u.cedula,u.nombre,'Bonos de finalización','Bono por completar mundo',
      bf.puntos,bf.otorgado_en,'Partida: '||bf.partida_id::text
    FROM public.sala_juegos_bonos_finalizacion bf JOIN public.usuarios u ON u.cedula=bf.cedula
    WHERE to_char(bf.otorgado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m
    UNION ALL
    SELECT u.cedula,u.nombre,'Mecanografía','Sesión '||coalesce(ms.velocidad,'registrada'),
      mr.puntos,mr.creada_en,'Velocidad: '||coalesce(ms.velocidad,'')||' · PPM: '||coalesce(ms.ppm::text,'')
    FROM public.mecanografia_recompensas mr JOIN public.usuarios u ON u.cedula=mr.cedula
    LEFT JOIN public.mecanografia_sesiones ms ON ms.id=mr.sesion_id
    WHERE mr.mes=m
    UNION ALL
    SELECT u.cedula,u.nombre,'Ajuste administrativo',coalesce(ap.categoria,'Ajuste manual'),
      ap.puntos,ap.creado_en,coalesce(ap.motivo,'Sin motivo registrado')||' · Registrado por: '||coalesce(ap.creado_por,'No especificado')
    FROM public.ajustes_puntos_admin ap JOIN public.usuarios u ON u.cedula=ap.cedula
    WHERE ap.mes=m
    UNION ALL
    SELECT u.cedula,u.nombre,'Rompecabezas','Nivel completado',
      rc.puntos,rc.completado_en,'Nivel: '||rc.nivel_id::text||' · Imagen: '||coalesce(rc.imagen_id::text,'')
    FROM public.rompecabezas_completados rc JOIN public.usuarios u ON u.cedula=rc.cedula
    WHERE to_char(rc.completado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m
  ) x;

  RETURN jsonb_set(
    jsonb_set(base::jsonb,'{fuentes_puntos}',fuentes::jsonb,true),
    '{movimientos_puntos}',movimientos::jsonb,true
  )::json;
END;
$function$;

NOTIFY pgrst, 'reload schema';
