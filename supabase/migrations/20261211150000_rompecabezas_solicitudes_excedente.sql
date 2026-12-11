-- Solicitudes auditables para el excedente de puntos del rompecabezas.
-- El usuario recibe automáticamente hasta 100 puntos diarios; el excedente queda pendiente.
CREATE TABLE IF NOT EXISTS public.rompecabezas_solicitudes_puntos (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  cedula text NOT NULL REFERENCES public.usuarios(cedula) ON DELETE CASCADE,
  intento_id uuid NOT NULL UNIQUE REFERENCES public.rompecabezas_intentos(id) ON DELETE CASCADE,
  nivel_id uuid NOT NULL REFERENCES public.rompecabezas_niveles(id) ON DELETE CASCADE,
  puntos_prometidos integer NOT NULL CHECK (puntos_prometidos > 0),
  puntos_otorgados integer NOT NULL DEFAULT 0 CHECK (puntos_otorgados >= 0),
  puntos_pendientes integer NOT NULL CHECK (puntos_pendientes > 0),
  mes text NOT NULL,
  estado text NOT NULL DEFAULT 'pendiente' CHECK (estado IN ('pendiente','aprobada','rechazada')),
  motivo_admin text,
  resuelta_por text,
  resuelta_en timestamptz,
  creada_en timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS rompecabezas_solicitudes_estado_fecha_idx ON public.rompecabezas_solicitudes_puntos(estado,creada_en DESC);
CREATE INDEX IF NOT EXISTS rompecabezas_solicitudes_cedula_fecha_idx ON public.rompecabezas_solicitudes_puntos(cedula,creada_en DESC);
ALTER TABLE public.rompecabezas_solicitudes_puntos ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.rompecabezas_solicitudes_puntos FROM anon,authenticated,PUBLIC;

CREATE OR REPLACE FUNCTION public.rompecabezas_admin_solicitudes_estado(p_admin text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,extensions AS $$
BEGIN
  PERFORM public._admin(p_admin);
  RETURN coalesce((SELECT jsonb_agg(jsonb_build_object(
    'id',s.id,'cedula',s.cedula,'nombre',u.nombre,'intento_id',s.intento_id,'nivel_id',s.nivel_id,
    'nivel',n.nombre,'piezas',n.piezas,'puntos_prometidos',s.puntos_prometidos,
    'puntos_otorgados',s.puntos_otorgados,'puntos_pendientes',s.puntos_pendientes,'mes',s.mes,
    'estado',s.estado,'motivo_admin',s.motivo_admin,'creada_en',s.creada_en,
    'resuelta_en',s.resuelta_en,'resuelta_por',s.resuelta_por
  ) ORDER BY CASE WHEN s.estado='pendiente' THEN 0 ELSE 1 END,s.creada_en DESC)
  FROM public.rompecabezas_solicitudes_puntos s
  JOIN public.usuarios u ON u.cedula=s.cedula
  JOIN public.rompecabezas_niveles n ON n.id=s.nivel_id),'[]'::jsonb);
END; $$;

CREATE OR REPLACE FUNCTION public.rompecabezas_admin_solicitud_resolver(
  p_admin text,p_solicitud uuid,p_aprobar boolean,p_motivo text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,extensions AS $$
DECLARE v public.rompecabezas_solicitudes_puntos%rowtype;
BEGIN
  PERFORM public._admin(p_admin);
  SELECT * INTO v FROM public.rompecabezas_solicitudes_puntos WHERE id=p_solicitud FOR UPDATE;
  IF v.id IS NULL THEN RAISE EXCEPTION 'No se encontró la solicitud'; END IF;
  IF v.estado<>'pendiente' THEN RAISE EXCEPTION 'Esta solicitud ya fue resuelta'; END IF;
  IF p_aprobar THEN
    INSERT INTO public.ajustes_puntos_admin(cedula,categoria,puntos,motivo,mes,creado_por)
    VALUES(v.cedula,'sala_juegos',v.puntos_pendientes,
      left('Excedente aprobado de rompecabezas: '||coalesce(p_motivo,'aprobación administrativa'),300),v.mes,p_admin);
  END IF;
  UPDATE public.rompecabezas_solicitudes_puntos
  SET estado=CASE WHEN p_aprobar THEN 'aprobada' ELSE 'rechazada' END,
      motivo_admin=nullif(btrim(coalesce(p_motivo,'')),''),
      resuelta_por=p_admin,resuelta_en=now()
  WHERE id=p_solicitud;
  RETURN jsonb_build_object('id',p_solicitud,'estado',CASE WHEN p_aprobar THEN 'aprobada' ELSE 'rechazada' END,
    'puntos_aprobados',CASE WHEN p_aprobar THEN v.puntos_pendientes ELSE 0 END);
END; $$;
REVOKE ALL ON FUNCTION public.rompecabezas_admin_solicitudes_estado(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.rompecabezas_admin_solicitud_resolver(text,uuid,boolean,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rompecabezas_admin_solicitudes_estado(text) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.rompecabezas_admin_solicitud_resolver(text,uuid,boolean,text) TO anon,authenticated;

CREATE OR REPLACE FUNCTION public.rompecabezas_finalizar(p_ced text,p_clave text,p_intento uuid,p_solucion integer[])
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,extensions AS $$
DECLARE
  v_attempt public.rompecabezas_intentos%rowtype;
  v_reward integer:=0; v_promised integer:=0; v_pending integer:=0; v_request uuid;
  v_partida uuid; v_already boolean:=false; v_elapsed integer; v_total integer;
  v_daily integer:=0; v_remaining integer:=0;
BEGIN
  PERFORM public._user(p_ced,p_clave);
  IF EXISTS(SELECT 1 FROM public.usuarios WHERE cedula=p_ced AND rol='creador') THEN
    RAISE EXCEPTION 'El perfil creador no participa en la Sala de juegos';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('rompecabezas:'||p_ced));
  SELECT * INTO v_attempt FROM public.rompecabezas_intentos
  WHERE id=p_intento AND cedula=p_ced AND finalizada_en IS NULL FOR UPDATE;
  IF v_attempt.id IS NULL THEN RAISE EXCEPTION 'La partida no existe o ya fue cerrada'; END IF;
  IF coalesce(array_length(p_solucion,1),0)<>v_attempt.piezas OR EXISTS(
    SELECT 1 FROM unnest(p_solucion) WITH ORDINALITY AS s(pieza,posicion)
    WHERE s.pieza IS NULL OR s.pieza<>s.posicion-1
  ) THEN RAISE EXCEPTION 'El tablero no tiene todas las fichas en su posición correcta'; END IF;
  v_elapsed:=extract(epoch from(clock_timestamp()-v_attempt.iniciada_en));
  IF v_elapsed<greatest(8,ceil(v_attempt.piezas*0.55)::integer) THEN
    RAISE EXCEPTION 'Sigue armando el rompecabezas antes de reclamar los puntos';
  END IF;
  IF v_elapsed>14400 THEN RAISE EXCEPTION 'La partida expiró. Inicia una nueva partida'; END IF;
  v_already:=exists(SELECT 1 FROM public.rompecabezas_completados WHERE cedula=p_ced AND nivel_id=v_attempt.nivel_id);
  IF NOT v_already THEN
    SELECT coalesce(sum(c.puntos),0)::integer INTO v_daily FROM public.rompecabezas_completados c
    WHERE c.cedula=p_ced AND (c.completado_en AT TIME ZONE 'America/Bogota')::date=(now() AT TIME ZONE 'America/Bogota')::date;
    v_remaining:=greatest(0,100-v_daily);
    v_promised:=greatest(0,v_attempt.puntos_configurados);
    v_reward:=least(v_promised,v_remaining);
    v_pending:=greatest(0,v_promised-v_reward);
    INSERT INTO public.sala_juegos_partidas(cedula,iniciada_en,finalizada_en,puntaje,puntos_otorgados,nivel_id,es_repeticion)
    VALUES(p_ced,v_attempt.iniciada_en,now(),1,v_reward,NULL,false) RETURNING id INTO v_partida;
    IF v_reward>0 THEN
      INSERT INTO public.sala_juegos_recompensas(cedula,partida_id,mes,puntos)
      VALUES(p_ced,v_partida,to_char(now() AT TIME ZONE 'America/Bogota','YYYY-MM'),v_reward);
    END IF;
    INSERT INTO public.rompecabezas_completados(cedula,nivel_id,imagen_id,intento_id,puntos,partida_id,legacy_extra_puntos)
    VALUES(p_ced,v_attempt.nivel_id,v_attempt.imagen_id,p_intento,v_reward,v_partida,0);
    IF v_pending>0 THEN
      INSERT INTO public.rompecabezas_solicitudes_puntos(cedula,intento_id,nivel_id,puntos_prometidos,puntos_otorgados,puntos_pendientes,mes)
      VALUES(p_ced,p_intento,v_attempt.nivel_id,v_promised,v_reward,v_pending,to_char(now() AT TIME ZONE 'America/Bogota','YYYY-MM'))
      RETURNING id INTO v_request;
    END IF;
  END IF;
  UPDATE public.rompecabezas_intentos SET finalizada_en=now(),puntos_otorgados=v_reward WHERE id=p_intento;
  SELECT coalesce(sum(puntos),0) INTO v_total FROM public.sala_juegos_recompensas WHERE cedula=p_ced;
  SELECT coalesce(sum(c.puntos),0)::integer INTO v_daily FROM public.rompecabezas_completados c
  WHERE c.cedula=p_ced AND (c.completado_en AT TIME ZONE 'America/Bogota')::date=(now() AT TIME ZONE 'America/Bogota')::date;
  RETURN jsonb_build_object('completed',true,'already_completed',v_already,'points_earned',v_reward,
    'points_promised',v_promised,'points_pending',v_pending,'request_id',v_request,'points_total',v_total,
    'points_today',v_daily,'daily_points_remaining',greatest(0,100-v_daily),'elapsed_seconds',v_elapsed);
END; $$;
REVOKE ALL ON FUNCTION public.rompecabezas_finalizar(text,text,uuid,integer[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rompecabezas_finalizar(text,text,uuid,integer[]) TO anon,authenticated;
