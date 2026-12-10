-- Kingo: evita contar dos veces los puntos de Rompecabezas.
-- Los puntos históricos se preservan; los nuevos completados se cuentan una sola vez.

ALTER TABLE public.rompecabezas_completados
  ADD COLUMN IF NOT EXISTS partida_id uuid,
  ADD COLUMN IF NOT EXISTS legacy_extra_puntos integer NOT NULL DEFAULT 0;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='rompecabezas_completados_partida_id_fkey' AND conrelid='public.rompecabezas_completados'::regclass) THEN
    ALTER TABLE public.rompecabezas_completados ADD CONSTRAINT rompecabezas_completados_partida_id_fkey FOREIGN KEY(partida_id) REFERENCES public.sala_juegos_partidas(id) ON DELETE SET NULL;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='rompecabezas_completados_legacy_extra_puntos_check' AND conrelid='public.rompecabezas_completados'::regclass) THEN
    ALTER TABLE public.rompecabezas_completados ADD CONSTRAINT rompecabezas_completados_legacy_extra_puntos_check CHECK(legacy_extra_puntos>=0);
  END IF;
END $$;

DO $
DECLARE v_total integer; v_matched integer; v_ambiguous integer;
BEGIN
  SELECT count(*) INTO v_total FROM public.rompecabezas_completados;
  SELECT count(*) INTO v_matched
  FROM public.rompecabezas_completados rc
  JOIN public.sala_juegos_partidas sp ON sp.cedula=rc.cedula
    AND sp.finalizada_en=rc.completado_en AND sp.puntos_otorgados=rc.puntos;
  SELECT count(*) INTO v_ambiguous FROM (
    SELECT rc.cedula,rc.nivel_id,rc.completado_en,rc.puntos,count(sp.id) n
    FROM public.rompecabezas_completados rc
    LEFT JOIN public.sala_juegos_partidas sp ON sp.cedula=rc.cedula
      AND sp.finalizada_en=rc.completado_en AND sp.puntos_otorgados=rc.puntos
    GROUP BY rc.cedula,rc.nivel_id,rc.completado_en,rc.puntos
    HAVING count(sp.id)>1
  ) x;
  IF v_total<>v_matched OR v_ambiguous>0 THEN
    RAISE EXCEPTION 'Migración cancelada: completados %, vinculados %, ambiguos %',v_total,v_matched,v_ambiguous;
  END IF;
END $;

UPDATE public.rompecabezas_completados rc
SET partida_id=sp.id, legacy_extra_puntos=rc.puntos
FROM public.sala_juegos_partidas sp
WHERE rc.partida_id IS NULL AND sp.cedula=rc.cedula
  AND sp.finalizada_en=rc.completado_en AND sp.puntos_otorgados=rc.puntos;

CREATE UNIQUE INDEX IF NOT EXISTS rompecabezas_completados_partida_id_uidx
  ON public.rompecabezas_completados(partida_id) WHERE partida_id IS NOT NULL;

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
  base:=public._detalle_base(m);

  SELECT coalesce(json_agg(json_build_object(
    'cedula',u.cedula,
    'nombre',u.nombre,
    'pts_sala_juegos',coalesce((
      SELECT sum(sr.puntos)
      FROM public.sala_juegos_recompensas sr
      WHERE sr.cedula=u.cedula AND sr.mes=m
        AND NOT EXISTS(SELECT 1 FROM public.rompecabezas_completados rc WHERE rc.partida_id=sr.partida_id)
    ),0),
    'pts_bonos_finalizacion',coalesce((SELECT sum(bf.puntos) FROM public.sala_juegos_bonos_finalizacion bf WHERE bf.cedula=u.cedula AND to_char(bf.otorgado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m),0),
    'pts_mecanografia',coalesce((SELECT sum(mr.puntos) FROM public.mecanografia_recompensas mr WHERE mr.cedula=u.cedula AND mr.mes=m),0),
    'pts_ajustes_admin',coalesce((SELECT sum(ap.puntos) FROM public.ajustes_puntos_admin ap WHERE ap.cedula=u.cedula AND ap.mes=m),0),
    'pts_rompecabezas',coalesce((SELECT sum(rc.puntos+rc.legacy_extra_puntos) FROM public.rompecabezas_completados rc WHERE rc.cedula=u.cedula AND to_char(rc.completado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m),0)
  ) ORDER BY u.nombre),'[]'::json)
  INTO fuentes
  FROM public.usuarios u
  WHERE u.rol<>'creador';

  SELECT coalesce(json_agg(json_build_object(
    'cedula',x.cedula,'nombre',x.nombre,'fuente',x.fuente,'concepto',x.concepto,
    'puntos',x.puntos,'fecha',x.fecha,'detalle',x.detalle
  ) ORDER BY x.fecha DESC),'[]'::json)
  INTO movimientos
  FROM (
    SELECT u.cedula,u.nombre,'Indicadores'::text fuente,i.nombre::text concepto,i.puntos::int puntos,
      r.fecha::timestamptz fecha,'Cumplimiento del indicador'::text detalle
    FROM public.registros r
    JOIN public.usuarios u ON u.cedula=r.cedula
    JOIN public.indicadores i ON i.id=r.indicador_id
    WHERE r.cumplido AND to_char(r.fecha,'YYYY-MM')=m

    UNION ALL
    SELECT u.cedula,u.nombre,'Atenciones increíbles',coalesce(nullif(po.numero_caso,''),'Atención aprobada'),
      po.puntos,po.creada,coalesce(po.descripcion,'Caso aprobado')
    FROM public.postulaciones po
    JOIN public.usuarios u ON u.cedula=po.cedula
    WHERE po.estado='aprobada' AND po.mes=m

    UNION ALL
    SELECT u.cedula,u.nombre,'Misiones',coalesce(mi.titulo,mi.nombre,'Misión aprobada'),
      mi.puntos,mc.validada_en,'Validada: '||coalesce(mi.descripcion,'')
    FROM public.misiones_completadas mc
    JOIN public.usuarios u ON u.cedula=mc.cedula
    JOIN public.misiones mi ON mi.id=mc.mision_id
    WHERE mc.estado='aprobada' AND to_char(mc.validada_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m

    UNION ALL
    SELECT u.cedula,u.nombre,'Sala de juegos','Recompensa de partida',
      sr.puntos,sr.creada_en,'Partida: '||sr.partida_id::text
    FROM public.sala_juegos_recompensas sr
    JOIN public.usuarios u ON u.cedula=sr.cedula
    WHERE sr.mes=m
      AND NOT EXISTS(SELECT 1 FROM public.rompecabezas_completados rc WHERE rc.partida_id=sr.partida_id)

    UNION ALL
    SELECT u.cedula,u.nombre,'Bonos de finalización','Bono por completar mundo',
      bf.puntos,bf.otorgado_en,'Partida: '||bf.partida_id::text
    FROM public.sala_juegos_bonos_finalizacion bf
    JOIN public.usuarios u ON u.cedula=bf.cedula
    WHERE to_char(bf.otorgado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m

    UNION ALL
    SELECT u.cedula,u.nombre,'Mecanografía','Sesión '||coalesce(ms.velocidad,'registrada'),
      mr.puntos,mr.creada_en,'Velocidad: '||coalesce(ms.velocidad,'')||' · PPM: '||coalesce(ms.ppm::text,'')
    FROM public.mecanografia_recompensas mr
    JOIN public.usuarios u ON u.cedula=mr.cedula
    LEFT JOIN public.mecanografia_sesiones ms ON ms.id=mr.sesion_id
    WHERE mr.mes=m

    UNION ALL
    SELECT u.cedula,u.nombre,'Ajuste administrativo',coalesce(ap.categoria,'Ajuste manual'),
      ap.puntos,ap.creado_en,coalesce(ap.motivo,'Sin motivo registrado')||' · Registrado por: '||coalesce(ap.creado_por,'No especificado')
    FROM public.ajustes_puntos_admin ap
    JOIN public.usuarios u ON u.cedula=ap.cedula
    WHERE ap.mes=m

    UNION ALL
    SELECT u.cedula,u.nombre,'Rompecabezas','Nivel completado',
      rc.puntos+rc.legacy_extra_puntos,rc.completado_en,
      'Nivel: '||rc.nivel_id::text||' · Imagen: '||coalesce(rc.imagen_id::text,'')
        ||CASE WHEN rc.legacy_extra_puntos>0 THEN ' · Incluye protección de puntos históricos' ELSE '' END
    FROM public.rompecabezas_completados rc
    JOIN public.usuarios u ON u.cedula=rc.cedula
    WHERE to_char(rc.completado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m
  ) x;

  RETURN jsonb_set(
    jsonb_set(base::jsonb,'{fuentes_puntos}',fuentes::jsonb,true),
    '{movimientos_puntos}',movimientos::jsonb,true
  )::json;
END;
$function$


CREATE OR REPLACE FUNCTION public._puntos_juegos_mes(p_ced text, p_mes text)
 RETURNS bigint
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  SELECT
    coalesce((
      SELECT sum(sr.puntos)::bigint
      FROM public.sala_juegos_recompensas sr
      WHERE sr.cedula=p_ced
        AND sr.mes=p_mes
        AND NOT EXISTS (
          SELECT 1 FROM public.rompecabezas_completados rc
          WHERE rc.partida_id=sr.partida_id
        )
    ),0)
    +
    coalesce((
      SELECT sum(rc.puntos+rc.legacy_extra_puntos)::bigint
      FROM public.rompecabezas_completados rc
      WHERE rc.cedula=p_ced
        AND to_char(rc.completado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=p_mes
    ),0);
$function$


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
    +public._puntos_juegos_mes(u.cedula,p_mes)
    +coalesce((SELECT sum(bf.puntos) FROM public.sala_juegos_bonos_finalizacion bf WHERE bf.cedula=u.cedula AND to_char(bf.otorgado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=p_mes),0)
    +coalesce((SELECT sum(mr.puntos) FROM public.mecanografia_recompensas mr WHERE mr.cedula=u.cedula AND mr.mes=p_mes),0)
    +coalesce((SELECT sum(ap.puntos) FROM public.ajustes_puntos_admin ap WHERE ap.cedula=u.cedula AND ap.mes=p_mes),0)
  FROM public.usuarios u
  WHERE u.rol<>'creador';
$function$


CREATE OR REPLACE FUNCTION public.mi_incentivo_puntos_periodo(p_ced text, p_clave text, p_incentivo_id bigint)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  v_meta integer;
  v_inicio date;
  v_fin date;
  v_total integer;
BEGIN
  PERFORM public._user(p_ced,p_clave);

  SELECT meta,(habilita_desde AT TIME ZONE 'America/Bogota')::date,(vigente_hasta AT TIME ZONE 'America/Bogota')::date
  INTO v_meta,v_inicio,v_fin
  FROM public.incentivos
  WHERE id=p_incentivo_id AND tipo_meta='puntos';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'No se encontró el incentivo por puntos';
  END IF;
  IF v_inicio IS NULL OR v_fin IS NULL THEN
    RAISE EXCEPTION 'El incentivo no tiene un periodo completo configurado';
  END IF;

  SELECT
    coalesce((SELECT sum(i.puntos) FROM public.registros r JOIN public.indicadores i ON i.id=r.indicador_id
      WHERE r.cedula=p_ced AND r.cumplido AND r.fecha BETWEEN v_inicio AND v_fin),0)
    +coalesce((SELECT sum(p.puntos) FROM public.postulaciones p
      WHERE p.cedula=p_ced AND p.estado='aprobada'
        AND ((coalesce(p.validada_en,p.creada) AT TIME ZONE 'America/Bogota')::date BETWEEN v_inicio AND v_fin)),0)
    +coalesce((SELECT sum(mi.puntos) FROM public.misiones_completadas mc JOIN public.misiones mi ON mi.id=mc.mision_id
      WHERE mc.cedula=p_ced AND mc.estado='aprobada'
        AND ((mc.validada_en AT TIME ZONE 'America/Bogota')::date BETWEEN v_inicio AND v_fin)),0)
    +coalesce((SELECT sum(sr.puntos) FROM public.sala_juegos_recompensas sr
      WHERE sr.cedula=p_ced
        AND ((sr.creada_en AT TIME ZONE 'America/Bogota')::date BETWEEN v_inicio AND v_fin)
        AND NOT EXISTS(SELECT 1 FROM public.rompecabezas_completados rc WHERE rc.partida_id=sr.partida_id)),0)
    +coalesce((SELECT sum(bf.puntos) FROM public.sala_juegos_bonos_finalizacion bf
      WHERE bf.cedula=p_ced AND ((bf.otorgado_en AT TIME ZONE 'America/Bogota')::date BETWEEN v_inicio AND v_fin)),0)
    +coalesce((SELECT sum(mr.puntos) FROM public.mecanografia_recompensas mr
      WHERE mr.cedula=p_ced AND ((mr.creada_en AT TIME ZONE 'America/Bogota')::date BETWEEN v_inicio AND v_fin)),0)
    +coalesce((SELECT sum(ap.puntos) FROM public.ajustes_puntos_admin ap
      WHERE ap.cedula=p_ced AND ((ap.creado_en AT TIME ZONE 'America/Bogota')::date BETWEEN v_inicio AND v_fin)),0)
    +coalesce((SELECT sum(rc.puntos+rc.legacy_extra_puntos) FROM public.rompecabezas_completados rc
      WHERE rc.cedula=p_ced AND ((rc.completado_en AT TIME ZONE 'America/Bogota')::date BETWEEN v_inicio AND v_fin)),0)
  INTO v_total;

  RETURN json_build_object('incentivo_id',p_incentivo_id,'puntos',coalesce(v_total,0),'meta',v_meta,'desde',v_inicio,'hasta',v_fin);
END;
$function$


CREATE OR REPLACE FUNCTION public.mi_panel(p_ced text, p_clave text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  m text:=to_char(now() AT TIME ZONE 'America/Bogota','YYYY-MM');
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
    'usuarios',(CASE WHEN (SELECT rol FROM public.usuarios WHERE cedula=p_ced)='creador'
      THEN (SELECT coalesce(json_agg(json_build_object('cedula',u2.cedula,'nombre',u2.nombre,'avatar_icono',coalesce(u2.avatar_icono,'🙂'),'avatar_config',u2.avatar_config) ORDER BY u2.nombre),'[]'::json) FROM public.usuarios u2 WHERE u2.rol<>'creador')
      ELSE '[]'::json END),
    'ranking',(SELECT coalesce(json_agg(json_build_object('cedula',x.cedula,'nombre',x.nombre,'puntos',x.puntos,'yo',x.cedula=p_ced,'avatar_icono',coalesce(u.avatar_icono,'🙂'),'avatar_config',u.avatar_config) ORDER BY x.puntos DESC,x.nombre),'[]'::json)
      FROM (
        SELECT u.cedula,u.nombre,
          coalesce((SELECT sum(i.puntos) FROM public.registros r JOIN public.indicadores i ON i.id=r.indicador_id WHERE r.cedula=u.cedula AND r.cumplido AND to_char(r.fecha,'YYYY-MM')=m),0)
          +coalesce((SELECT sum(p.puntos) FROM public.postulaciones p WHERE p.cedula=u.cedula AND p.estado='aprobada' AND p.mes=m),0)
          +coalesce((SELECT sum(mi.puntos) FROM public.misiones_completadas mc JOIN public.misiones mi ON mi.id=mc.mision_id WHERE mc.cedula=u.cedula AND mc.estado='aprobada' AND to_char(mc.validada_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m),0)
          +public._puntos_juegos_mes(u.cedula,m)
          +coalesce((SELECT sum(bf.puntos) FROM public.sala_juegos_bonos_finalizacion bf WHERE bf.cedula=u.cedula AND to_char(bf.otorgado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m),0)
          +coalesce((SELECT sum(mr.puntos) FROM public.mecanografia_recompensas mr WHERE mr.cedula=u.cedula AND mr.mes=m),0)
          +coalesce((SELECT sum(ap.puntos) FROM public.ajustes_puntos_admin ap WHERE ap.cedula=u.cedula AND ap.mes=m),0) AS puntos
        FROM public.usuarios u
        WHERE u.rol<>'creador'
      ) x
      JOIN public.usuarios u ON u.cedula=x.cedula),
    'incentivos',(SELECT coalesce(json_agg(i ORDER BY i.meta),'[]'::json) FROM public.incentivos i WHERE i.mes=m AND (i.vigente_hasta IS NULL OR i.vigente_hasta>=now())),
    'incentivos_historicos',(SELECT coalesce(json_agg(json_build_object('id',i.id,'nombre',i.nombre,'premio',i.premio,'mes',i.mes,'tipo_meta',i.tipo_meta,'ganadores',w.ganadores,'fecha_ganado',w.ultima_validacion) ORDER BY i.mes DESC,i.id DESC),'[]'::json)
      FROM public.incentivos i
      JOIN LATERAL (
        SELECT json_agg(json_build_object('cedula',iv.cedula,'nombre',u.nombre,'avatar_icono',coalesce(u.avatar_icono,'🙂'),'avatar_config',u.avatar_config,'resuelta_en',iv.resuelta_en) ORDER BY u.nombre) ganadores,
          max(iv.resuelta_en) ultima_validacion
        FROM public.incentivos_validacion iv
        JOIN public.usuarios u ON u.cedula=iv.cedula
        WHERE iv.incentivo_id=i.id AND iv.estado='aprobada'
      ) w ON w.ganadores IS NOT NULL
      WHERE i.mes<>m OR (i.vigente_hasta IS NOT NULL AND i.vigente_hasta<now())),
    'indicadores',(SELECT coalesce(json_agg(json_build_object('nombre',i.nombre,'puntos',i.puntos,'dias',(SELECT count(*) FROM public.registros r WHERE r.indicador_id=i.id AND r.cedula=p_ced AND r.cumplido AND to_char(r.fecha,'YYYY-MM')=m))),'[]') FROM public.indicadores i),
    'postulaciones',(SELECT coalesce(json_agg(p ORDER BY id DESC),'[]'::json) FROM public.postulaciones p WHERE cedula=p_ced)
  ) INTO res;

  RETURN res;
END;
$function$


CREATE OR REPLACE FUNCTION public.rompecabezas_finalizar(p_ced text, p_clave text, p_intento uuid, p_solucion integer[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  v_attempt public.rompecabezas_intentos%rowtype;
  v_reward integer:=0;
  v_partida uuid;
  v_already boolean:=false;
  v_elapsed integer;
  v_total integer;
  v_daily integer:=0;
  v_remaining integer:=0;
BEGIN
  PERFORM public._user(p_ced,p_clave);
  IF EXISTS(SELECT 1 FROM public.usuarios WHERE cedula=p_ced AND rol='creador') THEN
    RAISE EXCEPTION 'El perfil creador no participa en la Sala de juegos';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('rompecabezas:'||p_ced));
  SELECT * INTO v_attempt
  FROM public.rompecabezas_intentos
  WHERE id=p_intento AND cedula=p_ced AND finalizada_en IS NULL
  FOR UPDATE;

  IF v_attempt.id IS NULL THEN
    RAISE EXCEPTION 'La partida no existe o ya fue cerrada';
  END IF;

  IF coalesce(array_length(p_solucion,1),0)<>v_attempt.piezas
     OR EXISTS(
       SELECT 1 FROM unnest(p_solucion) WITH ORDINALITY AS s(pieza,posicion)
       WHERE s.pieza IS NULL OR s.pieza<>s.posicion-1
     ) THEN
    RAISE EXCEPTION 'El tablero no tiene todas las fichas en su posición correcta';
  END IF;

  v_elapsed:=extract(epoch from(clock_timestamp()-v_attempt.iniciada_en));
  IF v_elapsed<greatest(8,ceil(v_attempt.piezas*0.55)::integer) THEN
    RAISE EXCEPTION 'Sigue armando el rompecabezas antes de reclamar los puntos';
  END IF;
  IF v_elapsed>14400 THEN
    RAISE EXCEPTION 'La partida expiró. Inicia una nueva partida';
  END IF;

  v_already:=exists(
    SELECT 1 FROM public.rompecabezas_completados
    WHERE cedula=p_ced AND nivel_id=v_attempt.nivel_id
  );

  IF NOT v_already THEN
    SELECT coalesce(sum(c.puntos),0)::integer INTO v_daily
    FROM public.rompecabezas_completados c
    WHERE c.cedula=p_ced
      AND (c.completado_en AT TIME ZONE 'America/Bogota')::date=(now() AT TIME ZONE 'America/Bogota')::date;

    v_remaining:=greatest(0,100-v_daily);
    v_reward:=least(v_attempt.puntos_configurados,v_remaining);

    INSERT INTO public.sala_juegos_partidas(cedula,iniciada_en,finalizada_en,puntaje,puntos_otorgados,nivel_id,es_repeticion)
    VALUES(p_ced,v_attempt.iniciada_en,now(),1,v_reward,NULL,false)
    RETURNING id INTO v_partida;

    IF v_reward>0 THEN
      INSERT INTO public.sala_juegos_recompensas(cedula,partida_id,mes,puntos)
      VALUES(p_ced,v_partida,to_char(now() AT TIME ZONE 'America/Bogota','YYYY-MM'),v_reward);
    END IF;

    INSERT INTO public.rompecabezas_completados(
      cedula,nivel_id,imagen_id,intento_id,puntos,partida_id,legacy_extra_puntos
    )
    VALUES(p_ced,v_attempt.nivel_id,v_attempt.imagen_id,p_intento,v_reward,v_partida,0);
  END IF;

  UPDATE public.rompecabezas_intentos
  SET finalizada_en=now(),puntos_otorgados=v_reward
  WHERE id=p_intento;

  SELECT coalesce(sum(puntos),0) INTO v_total
  FROM public.sala_juegos_recompensas
  WHERE cedula=p_ced;

  SELECT coalesce(sum(c.puntos),0)::integer INTO v_daily
  FROM public.rompecabezas_completados c
  WHERE c.cedula=p_ced
    AND (c.completado_en AT TIME ZONE 'America/Bogota')::date=(now() AT TIME ZONE 'America/Bogota')::date;

  RETURN jsonb_build_object(
    'completed',true,
    'already_completed',v_already,
    'points_earned',v_reward,
    'points_total',v_total,
    'points_today',v_daily,
    'daily_points_remaining',greatest(0,100-v_daily),
    'elapsed_seconds',v_elapsed
  );
END;
$function$


REVOKE ALL ON FUNCTION public._puntos_juegos_mes(text,text) FROM PUBLIC,anon,authenticated;
