CREATE OR REPLACE FUNCTION public.mi_panel(p_ced text, p_clave text)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','extensions'
AS $function$
DECLARE
  m text := to_char(now() AT TIME ZONE 'America/Bogota','YYYY-MM');
  res json;
BEGIN
  PERFORM public._user(p_ced,p_clave);
  SELECT json_build_object(
    'nombre',(SELECT nombre FROM public.usuarios WHERE cedula=p_ced),
    'avatar_icono',(SELECT coalesce(avatar_icono,'🙂') FROM public.usuarios WHERE cedula=p_ced),
    'avatar_config',(SELECT avatar_config FROM public.usuarios WHERE cedula=p_ced),
    'mes',m,
    'rol',(SELECT rol FROM public.usuarios WHERE cedula=p_ced),
    'creadores',(SELECT coalesce(json_agg(json_build_object('cedula',c.cedula,'nombre',c.nombre,'avatar_icono',coalesce(c.avatar_icono,'🙂'),'avatar_config',c.avatar_config) ORDER BY c.nombre),'[]'::json) FROM public.usuarios c WHERE c.rol='creador'),
    'usuarios',(CASE WHEN (SELECT rol FROM public.usuarios WHERE cedula=p_ced)='creador' THEN (SELECT coalesce(json_agg(json_build_object('cedula',u2.cedula,'nombre',u2.nombre,'avatar_icono',coalesce(u2.avatar_icono,'🙂'),'avatar_config',u2.avatar_config) ORDER BY u2.nombre),'[]'::json) FROM public.usuarios u2 WHERE u2.rol<>'creador') ELSE '[]'::json END),
    'ranking',(SELECT coalesce(json_agg(json_build_object('cedula',x.cedula,'nombre',x.nombre,'puntos',x.puntos,'yo',x.cedula=p_ced,'avatar_icono',coalesce(u.avatar_icono,'🙂'),'avatar_config',u.avatar_config) ORDER BY x.puntos DESC,x.nombre),'[]'::json)
      FROM (
        SELECT u.cedula,u.nombre,
          coalesce((SELECT sum(i.puntos) FROM public.registros r JOIN public.indicadores i ON i.id=r.indicador_id WHERE r.cedula=u.cedula AND r.cumplido AND to_char(r.fecha,'YYYY-MM')=m),0)
          +coalesce((SELECT sum(p.puntos) FROM public.postulaciones p WHERE p.cedula=u.cedula AND p.estado='aprobada' AND p.mes=m),0)
          +coalesce((SELECT sum(mi.puntos) FROM public.misiones_completadas mc JOIN public.misiones mi ON mi.id=mc.mision_id WHERE mc.cedula=u.cedula AND mc.estado='aprobada' AND to_char(mc.validada_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m),0)
          +coalesce((SELECT sum(sr.puntos) FROM public.sala_juegos_recompensas sr WHERE sr.cedula=u.cedula AND sr.mes=m),0)
          +coalesce((SELECT sum(bf.puntos) FROM public.sala_juegos_bonos_finalizacion bf WHERE bf.cedula=u.cedula AND to_char(bf.otorgado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m),0)
          +coalesce((SELECT sum(mr.puntos) FROM public.mecanografia_recompensas mr WHERE mr.cedula=u.cedula AND mr.mes=m),0)
          +coalesce((SELECT sum(ap.puntos) FROM public.ajustes_puntos_admin ap WHERE ap.cedula=u.cedula AND ap.mes=m),0)
          +coalesce((SELECT sum(rc.puntos) FROM public.rompecabezas_completados rc WHERE rc.cedula=u.cedula AND to_char(rc.completado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m),0) AS puntos
        FROM public.usuarios u WHERE u.rol<>'creador'
      ) x JOIN public.usuarios u ON u.cedula=x.cedula),
    'incentivos',(SELECT coalesce(json_agg(i ORDER BY i.meta),'[]'::json) FROM public.incentivos i WHERE i.mes=m AND (i.vigente_hasta IS NULL OR i.vigente_hasta>=now())),
    'incentivos_historicos',(SELECT coalesce(json_agg(json_build_object('id',i.id,'nombre',i.nombre,'premio',i.premio,'mes',i.mes,'tipo_meta',i.tipo_meta,'ganadores',w.ganadores,'fecha_ganado',w.ultima_validacion) ORDER BY i.mes DESC,i.id DESC),'[]'::json)
      FROM public.incentivos i JOIN LATERAL (
        SELECT json_agg(json_build_object('cedula',iv.cedula,'nombre',u.nombre,'avatar_icono',coalesce(u.avatar_icono,'🙂'),'avatar_config',u.avatar_config,'resuelta_en',iv.resuelta_en) ORDER BY u.nombre) ganadores,
          max(iv.resuelta_en) ultima_validacion
        FROM public.incentivos_validacion iv JOIN public.usuarios u ON u.cedula=iv.cedula
        WHERE iv.incentivo_id=i.id AND iv.estado='aprobada'
      ) w ON w.ganadores IS NOT NULL
      WHERE i.mes<>m OR (i.vigente_hasta IS NOT NULL AND i.vigente_hasta<now())),
    'indicadores',(SELECT coalesce(json_agg(json_build_object('nombre',i.nombre,'puntos',i.puntos,'dias',(SELECT count(*) FROM public.registros r WHERE r.indicador_id=i.id AND r.cedula=p_ced AND r.cumplido AND to_char(r.fecha,'YYYY-MM')=m))),'[]') FROM public.indicadores i),
    'postulaciones',(SELECT coalesce(json_agg(p ORDER BY id DESC),'[]'::json) FROM public.postulaciones p WHERE cedula=p_ced)
  ) INTO res;
  RETURN res;
END;
$function$;
NOTIFY pgrst, 'reload schema';
