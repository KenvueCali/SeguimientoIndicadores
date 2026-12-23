-- Impide respuestas adicionales tras dos errores salvo que se active Segunda oportunidad.
CREATE OR REPLACE FUNCTION public.papa_caliente_responder(p_ced text, p_clave text, p_sala uuid, p_palabra text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  s public.papa_caliente_salas%rowtype;
  t public.papa_caliente_turnos%rowtype;
  v_norm text;
  v_valid boolean:=false;
  v_label text;
  v_source text:='KINGO';
  v_lex_version text;
  v_elapsed bigint;
  v_points numeric(12,2);
  v_max integer;
  v_attempts integer;
  v_second_attempt boolean:=false;
  v_double boolean:=false;
begin
  perform public._user(p_ced,p_clave);
  perform pg_advisory_xact_lock(hashtext(p_sala::text),hashtext(p_ced));

  select * into s
  from public.papa_caliente_salas
  where id=p_sala
  for update;

  if not found or s.estado<>'jugando' or s.jugador_actual<>p_ced then
    raise exception 'No es tu turno';
  end if;

  select * into t
  from public.papa_caliente_turnos
  where id=s.turno_actual_id
  for update;

  if not found then raise exception 'No se encontró el turno actual'; end if;

  if coalesce(t.intentos_incorrectos,0)>=3 then
    return jsonb_build_object('valida',false,'intentos_incorrectos',3,
      'mensaje','Ya utilizaste tus tres intentos. Pasa la papa.');
  end if;

  select coalesce(segunda_oportunidad_disponible,false) into v_second_attempt
  from public.papa_caliente_jugadores where sala_id=p_sala and cedula=p_ced for update;
  if coalesce(t.intentos_incorrectos,0)>=2 and v_second_attempt then
    update public.papa_caliente_jugadores set segunda_oportunidad_disponible=false
    where sala_id=p_sala and cedula=p_ced;
  else
    v_second_attempt:=false;
  end if;

  if coalesce(t.intentos_incorrectos,0)>=2 and not v_second_attempt then
    return jsonb_build_object('valida',false,'intentos_incorrectos',2,
      'mensaje','Ya agotaste tus dos intentos. Pasa la papa o activa Segunda oportunidad si tienes esa tarjeta.');
  end if;

  if clock_timestamp()>=s.turno_vence_en or clock_timestamp()>=t.vence_en then
    return jsonb_build_object(
      'valida',false,'expirado',true,
      'intentos_incorrectos',coalesce(t.intentos_incorrectos,0),
      'mensaje','Se agotó el tiempo de la participación o de la ronda.'
    );
  end if;

  if t.estado<>'activo' then
    raise exception 'Ya enviaste una palabra válida. Debes pasar la papa.';
  end if;

  if length(btrim(coalesce(p_palabra,'')))<2
    or length(btrim(p_palabra))>50
    or btrim(p_palabra) !~ '^[A-Za-zÁÉÍÓÚÜÑáéíóúüñ]{2,50}$'
  then
    update public.papa_caliente_turnos
    set intentos_incorrectos=case when coalesce(intentos_incorrectos,0)>=2 and v_second_attempt then 3 else least(coalesce(intentos_incorrectos,0)+1,2) end
    where id=t.id
    returning intentos_incorrectos into v_attempts;

    return jsonb_build_object(
      'valida',false,'intentos_incorrectos',v_attempts,
      'mensaje','Escribe una sola palabra válida, de 2 a 50 letras y sin espacios ni signos.'
    );
  end if;

  v_norm:=public.papa_caliente__normaliza(p_palabra);

  if position(public.papa_caliente__normaliza(t.letra) in v_norm)=0 then
    update public.papa_caliente_turnos
    set intentos_incorrectos=case when coalesce(intentos_incorrectos,0)>=2 and v_second_attempt then 3 else least(coalesce(intentos_incorrectos,0)+1,2) end
    where id=t.id
    returning intentos_incorrectos into v_attempts;

    return jsonb_build_object(
      'valida',false,'intentos_incorrectos',v_attempts,
      'mensaje','La palabra debe contener la letra '||t.letra||' en cualquier posición.'
    );
  end if;

  if exists(
    select 1
    from public.papa_caliente_palabras_aprendidas
    where categoria=t.categoria
      and palabra_normalizada=v_norm
      and estado='retirada'
  ) then
    update public.papa_caliente_turnos
    set intentos_incorrectos=case when coalesce(intentos_incorrectos,0)>=2 and v_second_attempt then 3 else least(coalesce(intentos_incorrectos,0)+1,2) end
    where id=t.id
    returning intentos_incorrectos into v_attempts;

    return jsonb_build_object(
      'valida',false,'intentos_incorrectos',v_attempts,
      'mensaje','Esta palabra fue retirada del banco comunitario tras una votación.'
    );
  end if;

  select nombre into v_label
  from public.papa_caliente_categorias
  where clave=t.categoria;

  select exists(
    select 1
    from public.papa_caliente_diccionario
    where categoria=t.categoria
      and palabra_normalizada=v_norm
  ) into v_valid;

  if v_valid then
    v_source:='KINGO';
  else
    select exists(
      select 1
      from public.papa_caliente_lexico_es l
      where l.palabra_normalizada=v_norm
        and exists(
          select 1
          from public.papa_caliente_categoria_etiquetas ce
          where ce.categoria=t.categoria
            and ce.etiqueta=any(l.etiquetas)
        )
    ) into v_valid;

    if v_valid then
      v_source:='WIKCIONARIO_ES';
      select version_fuente into v_lex_version
      from public.papa_caliente_lexico_sync
      where id=true;

      insert into public.papa_caliente_diccionario(
        categoria,palabra,palabra_normalizada,creada_por,fuente
      )
      values(t.categoria,btrim(p_palabra),v_norm,'KINGO_AUTO','WIKCIONARIO_ES')
      on conflict(categoria,palabra_normalizada) do nothing;
    else
      select exists(
        select 1
        from public.papa_caliente_palabras_aprendidas
        where categoria=t.categoria
          and palabra_normalizada=v_norm
          and estado='activa'
      ) into v_valid;

      if v_valid then v_source:='KINGO_COMUNIDAD'; end if;
    end if;
  end if;

  if not v_valid then
    update public.papa_caliente_turnos
    set intentos_incorrectos=case when coalesce(intentos_incorrectos,0)>=2 and v_second_attempt then 3 else least(coalesce(intentos_incorrectos,0)+1,2) end
    where id=t.id
    returning intentos_incorrectos into v_attempts;

    return jsonb_build_object(
      'valida',false,'intentos_incorrectos',v_attempts,
      'mensaje','La palabra no está registrada para '||coalesce(v_label,'esta categoría')||
        ' en el banco KINGO ni en la copia local temática de Wikcionario.'
    );
  end if;


  if not coalesce(s.permitir_palabras_repetidas,true) and exists(
    select 1
    from public.papa_caliente_respuestas
    where sala_id=p_sala
      and palabra_normalizada=v_norm
  ) then
    update public.papa_caliente_turnos
    set intentos_incorrectos=case when coalesce(intentos_incorrectos,0)>=2 and v_second_attempt then 3 else least(coalesce(intentos_incorrectos,0)+1,2) end
    where id=t.id
    returning intentos_incorrectos into v_attempts;

    return jsonb_build_object(
      'valida',false,
      'intentos_incorrectos',v_attempts,
      'mensaje','Esta palabra ya fue utilizada en esta partida. Prueba con otra palabra.'
    );
  end if;

  v_elapsed:=greatest(
    0,
    floor(extract(epoch from (clock_timestamp()-t.inicia_en))*1000)::bigint
  );

  select puntos_maximos_respuesta into v_max
  from public.papa_caliente_config
  where id=true;

  v_points:=round(
    coalesce(v_max,10)::numeric *
    greatest(0::numeric,1-(v_elapsed::numeric/(greatest(1,t.segundos)::numeric*1000))),
    2
  );

  select coalesce(doble_recompensa_disponible,false) into v_double
  from public.papa_caliente_jugadores where sala_id=p_sala and cedula=p_ced for update;
  if v_double then
    v_points:=v_points*2;
    update public.papa_caliente_jugadores set doble_recompensa_disponible=false
    where sala_id=p_sala and cedula=p_ced;
  end if;

  insert into public.papa_caliente_palabras_aprendidas(
    categoria,palabra_normalizada,palabra,fuente_validacion,aceptada_por,estado
  )
  values(t.categoria,v_norm,btrim(p_palabra),v_source,p_ced,'activa')
  on conflict(categoria,palabra_normalizada) do update
    set palabra=excluded.palabra,
        fuente_validacion=excluded.fuente_validacion,
        ultima_aceptacion_en=now(),
        aceptada_por=excluded.aceptada_por,
        estado='activa';

  insert into public.papa_caliente_respuestas(
    sala_id,turno_id,cedula,categoria,letra,palabra,palabra_normalizada,
    fuente_validacion,version_lexico
  )
  values(
    p_sala,t.id,p_ced,t.categoria,t.letra,btrim(p_palabra),v_norm,
    v_source,v_lex_version
  );

  update public.papa_caliente_turnos
  set estado='respondido',
      respondido_en=clock_timestamp(),
      palabra=btrim(p_palabra),
      palabra_normalizada=v_norm,
      puntos_obtenidos=v_points,
      tiempo_respuesta_ms=v_elapsed
  where id=t.id;

  update public.papa_caliente_jugadores
  set puntos_acumulados=puntos_acumulados+v_points,
      tiempo_respuesta_acumulado_ms=tiempo_respuesta_acumulado_ms+v_elapsed
  where sala_id=p_sala and cedula=p_ced;

  return jsonb_build_object(
    'valida',true,
    'fuente',v_source,
    'puntos',v_points,
    'tiempo_ms',v_elapsed,
    'puntos_maximos',v_max,
    'doble_recompensa',v_double,
    'intentos_incorrectos',coalesce(t.intentos_incorrectos,0),
    'mensaje','¡Correcto! Ganaste '||v_points||
      ' puntos por responder en '||round(v_elapsed::numeric/1000,2)||
      ' segundos. Pasa la papa antes de que termine tu participación de '||t.segundos||' segundos.'
  );
end;
$function$
;
