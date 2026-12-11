-- Persist hint usage per attempt so refreshing or resuming a game never restores spent hints.
ALTER TABLE public.rompecabezas_intentos
  ADD COLUMN IF NOT EXISTS pistas_usadas integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS ultima_pista_posicion integer;

ALTER TABLE public.rompecabezas_intentos
  DROP CONSTRAINT IF EXISTS rompecabezas_intentos_pistas_usadas_check;
ALTER TABLE public.rompecabezas_intentos
  ADD CONSTRAINT rompecabezas_intentos_pistas_usadas_check CHECK (pistas_usadas >= 0);

CREATE OR REPLACE FUNCTION public.rompecabezas_iniciar(p_ced text,p_clave text,p_nivel_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,extensions AS $$
DECLARE
  v_level public.rompecabezas_niveles%rowtype;
  v_image public.rompecabezas_imagenes%rowtype;
  v_attempt public.rompecabezas_intentos%rowtype;
  v_resumed boolean:=false;
  v_hint_limit integer:=0;
BEGIN
  PERFORM public._user(p_ced,p_clave);
  IF EXISTS(SELECT 1 FROM public.usuarios WHERE cedula=p_ced AND rol='creador') THEN
    RAISE EXCEPTION 'El perfil creador no participa en la Sala de juegos';
  END IF;
  SELECT * INTO v_level FROM public.rompecabezas_niveles WHERE id=p_nivel_id AND activa;
  IF v_level.id IS NULL THEN RAISE EXCEPTION 'Este nivel no está disponible'; END IF;
  SELECT * INTO v_attempt FROM public.rompecabezas_intentos
  WHERE cedula=p_ced AND nivel_id=p_nivel_id AND finalizada_en IS NULL AND iniciada_en>now()-interval '4 hours'
  ORDER BY iniciada_en DESC LIMIT 1 FOR UPDATE;
  IF v_attempt.id IS NOT NULL THEN
    SELECT * INTO v_image FROM public.rompecabezas_imagenes WHERE id=v_attempt.imagen_id AND activa;
    IF v_image.id IS NOT NULL THEN v_resumed:=true;
    ELSE
      UPDATE public.rompecabezas_intentos SET finalizada_en=now() WHERE id=v_attempt.id;
      v_attempt.id:=NULL;
    END IF;
  END IF;
  IF v_attempt.id IS NULL THEN
    SELECT * INTO v_image FROM public.rompecabezas_imagenes WHERE nivel_id=p_nivel_id AND activa ORDER BY random() LIMIT 1;
    IF v_image.id IS NULL THEN RAISE EXCEPTION 'Este nivel todavía no tiene imágenes disponibles'; END IF;
    INSERT INTO public.rompecabezas_intentos(cedula,nivel_id,imagen_id,piezas,puntos_configurados,solucion,guardado_en,pistas_usadas)
    VALUES(p_ced,p_nivel_id,v_image.id,v_level.piezas,v_level.puntos,array_fill(-1,array[v_level.piezas]),now(),0)
    RETURNING * INTO v_attempt;
  END IF;
  v_hint_limit:=CASE WHEN v_attempt.piezas>=625 THEN 2 WHEN v_attempt.piezas>=361 THEN 4 ELSE 0 END;
  RETURN jsonb_build_object(
    'attempt_id',v_attempt.id,'level_id',v_level.id,'level_name',v_level.nombre,
    'image_id',v_image.id,'image_name',v_image.nombre,'image_data',v_image.imagen_data,
    'pieces',v_attempt.piezas,'points',v_attempt.puntos_configurados,'started_at',v_attempt.iniciada_en,
    'solution',coalesce(v_attempt.solucion,array_fill(-1,array[v_attempt.piezas])),
    'resumed',v_resumed,'saved_at',v_attempt.guardado_en,
    'hints_limit',v_hint_limit,'hints_used',v_attempt.pistas_usadas,
    'hints_remaining',greatest(0,v_hint_limit-v_attempt.pistas_usadas)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rompecabezas_usar_pista(p_ced text,p_clave text,p_intento uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,extensions AS $$
DECLARE
  v_attempt public.rompecabezas_intentos%rowtype;
  v_solution integer[];
  v_limit integer;
  v_target integer;
  v_source integer;
  v_displaced integer;
BEGIN
  PERFORM public._user(p_ced,p_clave);
  SELECT * INTO v_attempt FROM public.rompecabezas_intentos
  WHERE id=p_intento AND cedula=p_ced AND finalizada_en IS NULL
    AND iniciada_en>now()-interval '4 hours'
  FOR UPDATE;
  IF v_attempt.id IS NULL THEN RAISE EXCEPTION 'La partida ya no está disponible'; END IF;

  v_limit:=CASE WHEN v_attempt.piezas>=625 THEN 2 WHEN v_attempt.piezas>=361 THEN 4 ELSE 0 END;
  IF v_limit=0 THEN RAISE EXCEPTION 'Este nivel no tiene pistas disponibles'; END IF;
  IF v_attempt.pistas_usadas>=v_limit THEN RAISE EXCEPTION 'Ya utilizaste todas las pistas de este nivel'; END IF;

  v_solution:=coalesce(v_attempt.solucion,array_fill(-1,array[v_attempt.piezas]));
  SELECT ordinality::integer INTO v_target
  FROM unnest(v_solution) WITH ORDINALITY AS s(piece,ordinality)
  WHERE s.piece<>s.ordinality-1
  ORDER BY ordinality LIMIT 1;
  IF v_target IS NULL THEN RAISE EXCEPTION 'El tablero ya está completo'; END IF;

  v_source:=array_position(v_solution,v_target-1);
  v_displaced:=v_solution[v_target];
  IF v_source IS NOT NULL AND v_source<>v_target THEN
    v_solution[v_source]:=v_displaced;
  END IF;
  v_solution[v_target]:=v_target-1;

  UPDATE public.rompecabezas_intentos
  SET solucion=v_solution,guardado_en=now(),
      pistas_usadas=pistas_usadas+1,ultima_pista_posicion=v_target-1
  WHERE id=p_intento;

  RETURN jsonb_build_object(
    'solution',v_solution,
    'target_slot',v_target-1,
    'hints_used',v_attempt.pistas_usadas+1,
    'hints_limit',v_limit,
    'hints_remaining',v_limit-v_attempt.pistas_usadas-1,
    'saved',true
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rompecabezas_usar_pista(text,text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rompecabezas_usar_pista(text,text,uuid) TO anon,authenticated;
