-- Mostrar también los excedentes aprobados por administración en el total histórico del rompecabezas.
-- El contador diario continúa considerando solo la recompensa automática, para no convertir aprobaciones en puntos automáticos futuros.
CREATE OR REPLACE FUNCTION public.rompecabezas_usuario_estado(p_ced text,p_clave text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,extensions AS $$
BEGIN
  PERFORM public._user(p_ced,p_clave);
  IF EXISTS(SELECT 1 FROM public.usuarios WHERE cedula=p_ced AND rol='creador') THEN
    RAISE EXCEPTION 'El perfil creador no participa en la Sala de juegos';
  END IF;
  RETURN jsonb_build_object(
    'levels',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'id',n.id,'name',n.nombre,'order',n.orden,'pieces',n.piezas,'points',n.puntos,
      'images_count',(SELECT count(*) FROM public.rompecabezas_imagenes i WHERE i.nivel_id=n.id AND i.activa),
      'completed',EXISTS(SELECT 1 FROM public.rompecabezas_completados c WHERE c.cedula=p_ced AND c.nivel_id=n.id),
      'completed_at',(SELECT c.completado_en FROM public.rompecabezas_completados c WHERE c.cedula=p_ced AND c.nivel_id=n.id),
      'has_progress',EXISTS(SELECT 1 FROM public.rompecabezas_intentos a WHERE a.cedula=p_ced AND a.nivel_id=n.id AND a.finalizada_en IS NULL AND a.iniciada_en>now()-interval '4 hours'),
      'progress_saved_at',(SELECT max(a.guardado_en) FROM public.rompecabezas_intentos a WHERE a.cedula=p_ced AND a.nivel_id=n.id AND a.finalizada_en IS NULL AND a.iniciada_en>now()-interval '4 hours')
    ) ORDER BY n.orden,n.creado_en) FROM public.rompecabezas_niveles n WHERE n.activa),'[]'::jsonb),
    'completed_count',(SELECT count(*) FROM public.rompecabezas_completados WHERE cedula=p_ced),
    'points_total',
      (SELECT coalesce(sum(puntos),0) FROM public.sala_juegos_recompensas WHERE cedula=p_ced)
      +(SELECT coalesce(sum(puntos),0) FROM public.ajustes_puntos_admin
        WHERE cedula=p_ced AND categoria='sala_juegos'
          AND motivo LIKE 'Excedente aprobado de rompecabezas:%'),
    'points_today',(SELECT coalesce(sum(c.puntos),0) FROM public.rompecabezas_completados c
      WHERE c.cedula=p_ced AND (c.completado_en AT TIME ZONE 'America/Bogota')::date=(now() AT TIME ZONE 'America/Bogota')::date),
    'daily_points_remaining',greatest(0,100-(SELECT coalesce(sum(c.puntos),0) FROM public.rompecabezas_completados c
      WHERE c.cedula=p_ced AND (c.completado_en AT TIME ZONE 'America/Bogota')::date=(now() AT TIME ZONE 'America/Bogota')::date))
  );
END; $$;
REVOKE ALL ON FUNCTION public.rompecabezas_usuario_estado(text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rompecabezas_usuario_estado(text,text) TO anon,authenticated;
