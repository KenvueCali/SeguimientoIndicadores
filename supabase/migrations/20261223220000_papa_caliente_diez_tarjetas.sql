-- Papa Caliente: implementación transaccional de las 10 tarjetas restantes.
alter table public.papa_caliente_salas
  add column if not exists proxima_penalizacion_segundos integer not null default 0;
alter table public.papa_caliente_jugadores
  add column if not exists segunda_oportunidad_disponible boolean not null default false,
  add column if not exists doble_recompensa_disponible boolean not null default false,
  add column if not exists silencio_siguiente_turno boolean not null default false,
  add column if not exists silencio_aplicado_turno_id bigint;

CREATE OR REPLACE FUNCTION public.papa_caliente__avanzar(p_sala uuid, p_destino text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  s public.papa_caliente_salas%rowtype;
  t public.papa_caliente_turnos%rowtype;
  v_next text;
  v_round integer;
  v_letter text;
  v_cat text;
  v_turn_id bigint;
  v_active integer;
  v_eligible integer;
  v_now timestamptz:=clock_timestamp();
  v_round_end timestamptz;
  v_turn_end timestamptz;
  v_new_round boolean:=false;
  v_turn_seconds integer;
  v_speed_penalty integer:=0;
  v_current_order integer;
  v_direction integer;
  v_saved_count integer:=0;
begin
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or s.estado<>'jugando' then
    return jsonb_build_object('estado','no_activa');
  end if;

  v_new_round:=s.turno_vence_en is null or s.turno_vence_en<=v_now;

  if s.jugador_actual is not null and s.turno_actual_id is not null then
    update public.papa_caliente_jugadores
    set silencio_siguiente_turno=false,silencio_aplicado_turno_id=null
    where sala_id=p_sala and cedula=s.jugador_actual
      and silencio_siguiente_turno=true
      and coalesce(silencio_aplicado_turno_id,0)<>s.turno_actual_id;
  end if;

  if v_new_round then
    select * into t from public.papa_caliente_turnos where id=s.turno_actual_id for update;
    if found and t.estado in ('activo','respondido') then
      update public.papa_caliente_turnos set estado='expirado' where id=t.id;
      update public.papa_caliente_jugadores
      set salvavidas_disponible=false
      where sala_id=p_sala and cedula=t.jugador_cedula
        and estado='activo' and salvavidas_disponible=true;
      get diagnostics v_saved_count = row_count;
      if v_saved_count=0 then
        update public.papa_caliente_jugadores
        set estado='eliminado',eliminado_en=v_now
        where sala_id=p_sala and cedula=t.jugador_cedula and estado='activo';
      else
        insert into public.papa_caliente_tarjetas_eventos
          (sala_id,jugador_cedula,ronda,tarjeta_clave,tipo_evento,datos)
        values(p_sala,t.jugador_cedula,s.ronda,'salvavidas','efecto_aplicado',
          jsonb_build_object('resultado','eliminacion_evitada','animacion','salvavidas'));
      end if;
    end if;
  end if;

  select count(*) into v_active
  from public.papa_caliente_jugadores
  where sala_id=p_sala and estado='activo';

  if v_active<=1 or (v_new_round and s.ronda>=s.rondas_maximas) then
    perform public.papa_caliente__finalizar(p_sala);
    return jsonb_build_object('finalizada',true,
      'motivo',case when v_active<=1 then 'un_solo_jugador' else 'rondas_completadas' end);
  end if;

  v_round:=case when v_new_round then s.ronda+1 else s.ronda end;
  v_round_end:=case when v_new_round
    then v_now+make_interval(secs=>greatest(1,coalesce(s.duracion_ronda_segundos,s.reloj_ronda_segundos,60)))
    else s.turno_vence_en end;

  select orden_circulacion into v_current_order
  from public.papa_caliente_jugadores
  where sala_id=p_sala and cedula=s.jugador_actual;

  v_direction:=coalesce(s.sentido_circulacion,1);

  select count(*) into v_eligible
  from public.papa_caliente_jugadores
  where sala_id=p_sala and estado='activo'
    and (exclusion_hasta_ronda is null or exclusion_hasta_ronda<v_round);

  if not v_new_round and v_eligible=0 then
    return jsonb_build_object('esperando',true,'motivo','sin_siguiente_jugador_elegible',
      'ronda',s.ronda,'segundos_ronda',greatest(0,ceil(extract(epoch from (v_round_end-v_now)))::integer));
  end if;

  if not v_new_round and v_eligible=1 and v_active>1 then
    return jsonb_build_object('esperando',true,'motivo','un_solo_jugador_activo_por_tarjetas',
      'ronda',s.ronda,'segundos_ronda',greatest(0,ceil(extract(epoch from (v_round_end-v_now)))::integer));
  end if;

  if v_new_round then
    update public.papa_caliente_jugadores
    set exclusion_hasta_ronda=null
    where sala_id=p_sala and exclusion_hasta_ronda is not null
      and exclusion_hasta_ronda<v_round;
  end if;

  if p_destino is not null then
    select cedula into v_next
    from public.papa_caliente_jugadores
    where sala_id=p_sala and cedula=p_destino and estado='activo'
      and (exclusion_hasta_ronda is null or exclusion_hasta_ronda<v_round)
      and (v_new_round or cedula<>s.jugador_actual);
    if v_next is null then
      raise exception 'Selecciona otro jugador que siga activo y pueda participar en esta ronda.';
    end if;
  else
    select j.cedula into v_next
    from public.papa_caliente_jugadores j
    where j.sala_id=p_sala and j.estado='activo'
      and (j.exclusion_hasta_ronda is null or j.exclusion_hasta_ronda<v_round)
      and (v_new_round or j.cedula<>s.jugador_actual)
    order by
      case
        when v_current_order is null then 0
        when v_direction=1 and j.orden_circulacion>v_current_order then 0
        when v_direction=-1 and j.orden_circulacion<v_current_order then 0
        else 1
      end,
      case when v_direction=1 then j.orden_circulacion end asc,
      case when v_direction=-1 then j.orden_circulacion end desc,
      j.unido_en,j.cedula
    limit 1;
  end if;

  if v_next is null then
    return jsonb_build_object('esperando',true,'motivo','sin_siguiente_jugador_elegible',
      'ronda',v_round,'segundos_ronda',greatest(0,ceil(extract(epoch from (v_round_end-v_now)))::integer));
  end if;

  v_letter:=substr('ABCDEFGHIJKLMNÑOPQRSTUVWXYZ',1+floor(random()*27)::integer,1);
  v_cat:=case when s.modo_aleatorio
    then s.categorias[1+floor(random()*array_length(s.categorias,1))::integer]
    else s.categorias[1+((v_round-1)%array_length(s.categorias,1))]
  end;

  v_speed_penalty:=least(10,greatest(0,coalesce(s.proxima_penalizacion_segundos,0)));
  v_turn_end:=least(v_now+make_interval(secs=>greatest(1,coalesce(s.tiempo_respuesta_segundos,20)-v_speed_penalty)),v_round_end);
  v_turn_seconds:=greatest(1,ceil(extract(epoch from (v_turn_end-v_now)))::integer);

  insert into public.papa_caliente_turnos(
    sala_id,ronda,jugador_cedula,categoria,letra,segundos,inicia_en,vence_en
  ) values (
    p_sala,v_round,v_next,v_cat,v_letter,v_turn_seconds,v_now,v_turn_end
  ) returning id into v_turn_id;

  update public.papa_caliente_salas
  set ronda=v_round,jugador_actual=v_next,turno_actual_id=v_turn_id,
      letra=v_letter,turno_inicia_en=v_now,turno_vence_en=v_round_end,
      tiempo_actual=greatest(1,ceil(extract(epoch from (v_round_end-v_now)))::integer),
      tiempo_extra_acumulado_segundos=case when v_new_round then 0 else tiempo_extra_acumulado_segundos end,
      proxima_penalizacion_segundos=0
  where id=p_sala;

  insert into public.papa_caliente_tarjetas_eventos
    (sala_id,jugador_cedula,ronda,tipo_evento,datos)
  values(p_sala,v_next,v_round,'circulacion',jsonb_build_object(
    'desde',s.jugador_actual,'hacia',v_next,'sentido',v_direction,'nueva_ronda',v_new_round
  ));

  return jsonb_build_object(
    'ronda',v_round,'jugador_actual',v_next,'letra',v_letter,
    'categoria',v_cat,'segundos_participacion',v_turn_seconds,
    'segundos_ronda',greatest(0,ceil(extract(epoch from (v_round_end-v_now)))::integer),
    'turno_id',v_turn_id,'reloj_global',true,'nueva_ronda',v_new_round,
    'sentido_circulacion',v_direction
  );
end;
$function$;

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
$function$;

CREATE OR REPLACE FUNCTION public.papa_caliente_mi_turno_estado(p_ced text, p_clave text, p_sala uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  s public.papa_caliente_salas%rowtype;
  t public.papa_caliente_turnos%rowtype;
  v_attempts integer:=0;
  v_is_current boolean:=false;
  v_can_pass boolean:=false;
  v_second boolean:=false;
begin
  perform public._user(p_ced,p_clave);

  select * into s
  from public.papa_caliente_salas
  where id=p_sala;

  if not found or not exists(
    select 1 from public.papa_caliente_jugadores
    where sala_id=p_sala and cedula=p_ced
  ) then
    raise exception 'No tienes acceso a esta sala';
  end if;

  if s.estado='jugando' and s.jugador_actual=p_ced then
    select * into t
    from public.papa_caliente_turnos
    where id=s.turno_actual_id;

    if found and t.jugador_cedula=p_ced then
      v_is_current:=true;
      v_attempts:=least(3,greatest(0,coalesce(t.intentos_incorrectos,0)));
      select coalesce(segunda_oportunidad_disponible,false) into v_second
      from public.papa_caliente_jugadores where sala_id=p_sala and cedula=p_ced;
      v_can_pass:=t.estado='activo'
        and v_attempts>=2
        and s.turno_vence_en is not null
        and t.vence_en is not null
        and clock_timestamp()<s.turno_vence_en
        and clock_timestamp()<t.vence_en
        and exists(
          select 1 from public.papa_caliente_jugadores
          where sala_id=p_sala and estado='activo' and cedula<>p_ced
        );
    end if;
  end if;

  return jsonb_build_object(
    'es_turno_actual',v_is_current,
    'intentos_incorrectos',v_attempts,
    'segunda_oportunidad_disponible',v_second,
    'puede_pasarpapa_aleatorio',v_can_pass
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.papa_caliente_tarjetas_estado(p_ced text, p_clave text, p_sala uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_enabled boolean;
  v_player public.papa_caliente_jugadores%rowtype;
  v_now timestamptz:=clock_timestamp();
begin
  perform public._user(p_ced,p_clave);

  select tarjetas_habilitadas into v_enabled
  from public.papa_caliente_salas
  where id=p_sala and exists (
    select 1 from public.papa_caliente_jugadores
    where sala_id=p_sala and cedula=p_ced
  );

  if not found then raise exception 'No tienes acceso a esta sala'; end if;

  select * into v_player from public.papa_caliente_jugadores
  where sala_id=p_sala and cedula=p_ced;

  return jsonb_build_object(
    'habilitadas',coalesce(v_enabled,false),
    'maximo_mano',3,
    'efectos_activos',jsonb_build_object(
      'escudo',coalesce(v_player.escudo_disponible,false),
      'reflejo',coalesce(v_player.reflejo_disponible,false),
      'invisibilidad',coalesce(v_player.invisibilidad_hasta>v_now,false),
      'salvavidas',coalesce(v_player.salvavidas_disponible,false),
      'segunda_oportunidad',coalesce(v_player.segunda_oportunidad_disponible,false),
      'doble_recompensa',coalesce(v_player.doble_recompensa_disponible,false),
      'silencio_siguiente_turno',coalesce(v_player.silencio_siguiente_turno,false)
    ),
    'cartas',case when coalesce(v_enabled,false) then (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',i.id,'clave',i.tarjeta_clave,'nombre',c.nombre,
        'categoria',c.categoria,'descripcion',c.descripcion,
        'estado',i.estado,'origen',i.origen,'ronda',i.ronda_asignada,
        'asignada_en',i.asignada_en,'usada_en',i.usada_en
      ) order by i.asignada_en,i.id),'[]'::jsonb)
      from public.papa_caliente_tarjetas_inventario i
      join public.papa_caliente_tarjetas_catalogo c on c.clave=i.tarjeta_clave
      where i.sala_id=p_sala and i.jugador_cedula=p_ced
        and i.estado in ('disponible','usada')
    ) else '[]'::jsonb end
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.papa_caliente_tarjeta_activar(p_ced text, p_clave text, p_sala uuid, p_tarjeta_id uuid, p_objetivo text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  s public.papa_caliente_salas%rowtype;
  v_player public.papa_caliente_jugadores%rowtype;
  v_target public.papa_caliente_jugadores%rowtype;
  v_card public.papa_caliente_tarjetas_inventario%rowtype;
  v_effect jsonb;
  v_next jsonb;
  v_direction smallint;
  v_bonus integer:=0;
  v_roll integer:=0;
  v_stolen uuid;
  v_new_key text;
  v_hand_count integer:=0;
  v_now timestamptz:=clock_timestamp();
begin
  perform public._user(p_ced,p_clave);

  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or s.estado<>'jugando' or not coalesce(s.tarjetas_habilitadas,false) then
    raise exception 'Las tarjetas no están habilitadas en esta partida';
  end if;
  if s.turno_vence_en is null or s.turno_vence_en<=v_now then
    raise exception 'El reloj global de la ronda ya terminó';
  end if;

  select * into v_player from public.papa_caliente_jugadores
  where sala_id=p_sala and cedula=p_ced for update;
  if not found or v_player.estado<>'activo'
     or (v_player.exclusion_hasta_ronda is not null and v_player.exclusion_hasta_ronda>=s.ronda) then
    raise exception 'Solo los participantes activos y habilitados pueden usar tarjetas';
  end if;
  if coalesce(v_player.silencio_siguiente_turno,false)
     and s.jugador_actual=p_ced
     and coalesce(v_player.silencio_aplicado_turno_id,0)<>coalesce(s.turno_actual_id,0) then
    raise exception 'Silencio está activo durante tu siguiente turno: no puedes usar tarjetas hasta pasarlo.';
  end if;

  select i.* into v_card from public.papa_caliente_tarjetas_inventario i
  where i.id=p_tarjeta_id and i.sala_id=p_sala
    and i.jugador_cedula=p_ced and i.estado='disponible' for update;
  if not found then raise exception 'La tarjeta ya no está disponible en tu mano'; end if;

  if exists(select 1 from public.papa_caliente_tarjetas_eventos
    where sala_id=p_sala and jugador_cedula=p_ced
      and ronda=s.ronda and tipo_evento='tarjeta_activada') then
    raise exception 'Ya utilizaste una tarjeta durante esta ronda';
  end if;

  if v_card.tarjeta_clave not in
    ('eliminacion','pasar_turno','reverso','revolucion','escudo','reflejo','invisibilidad','salvavidas',
     'tiempo_extra','congelar_reloj','a_toda_velocidad','intercambio','segunda_oportunidad',
     'azar','robo_de_carta','doble_recompensa','regalo_sorpresa','silencio') then
    raise exception 'Esta tarjeta todavía no tiene un efecto habilitado';
  end if;

  if v_card.tarjeta_clave in ('eliminacion','pasar_turno','intercambio','robo_de_carta','silencio') then
    if p_objetivo is null or p_objetivo=p_ced then raise exception 'Selecciona otro participante activo'; end if;
    select * into v_target from public.papa_caliente_jugadores
    where sala_id=p_sala and cedula=p_objetivo and estado='activo'
      and (exclusion_hasta_ronda is null or exclusion_hasta_ronda<s.ronda)
    for update;
    if not found then raise exception 'El objetivo ya no está activo o no puede participar en esta ronda'; end if;
    if v_card.tarjeta_clave in ('eliminacion','robo_de_carta','silencio') and v_target.invisibilidad_hasta>v_now then
      raise exception 'Ese participante está protegido por Invisibilidad';
    end if;
  elsif p_objetivo is not null then
    raise exception 'Esta tarjeta no requiere seleccionar un objetivo';
  end if;

  if v_card.tarjeta_clave='escudo' and v_player.escudo_disponible then
    raise exception 'Ya tienes un Escudo activo';
  elsif v_card.tarjeta_clave='reflejo' and v_player.reflejo_disponible then
    raise exception 'Ya tienes Reflejo activo';
  elsif v_card.tarjeta_clave='invisibilidad' and v_player.invisibilidad_hasta>v_now then
    raise exception 'Invisibilidad ya está activa';
  elsif v_card.tarjeta_clave='salvavidas' and v_player.salvavidas_disponible then
    raise exception 'Ya tienes un Salvavidas activo';
  elsif v_card.tarjeta_clave='segunda_oportunidad' and v_player.segunda_oportunidad_disponible then
    raise exception 'Ya tienes una Segunda oportunidad activa';
  elsif v_card.tarjeta_clave='doble_recompensa' and v_player.doble_recompensa_disponible then
    raise exception 'Ya tienes una Doble recompensa activa';
  elsif v_card.tarjeta_clave='silencio' and coalesce(v_target.silencio_siguiente_turno,false) then
    raise exception 'Ese participante ya tiene Silencio pendiente';
  end if;

  update public.papa_caliente_tarjetas_inventario set estado='usada',usada_en=v_now
  where id=v_card.id and estado='disponible';
  if not found then raise exception 'La tarjeta ya fue consumida'; end if;

  if v_card.tarjeta_clave='reverso' then
    update public.papa_caliente_salas
    set sentido_circulacion=case when sentido_circulacion=1 then -1 else 1 end
    where id=p_sala returning sentido_circulacion into v_direction;
    v_effect:=jsonb_build_object('resultado','sentido_invertido','sentido',v_direction,'animacion','reverso');

  elsif v_card.tarjeta_clave='revolucion' then
    with shuffled as (
      select cedula,-row_number() over(order by gen_random_uuid(),cedula)::integer as nuevo_orden
      from public.papa_caliente_jugadores where sala_id=p_sala
    )
    update public.papa_caliente_jugadores j set orden_circulacion=shuffled.nuevo_orden
    from shuffled where j.sala_id=p_sala and j.cedula=shuffled.cedula;
    with normalized as (
      select cedula,row_number() over(order by abs(orden_circulacion),cedula)::integer as nuevo_orden
      from public.papa_caliente_jugadores where sala_id=p_sala
    )
    update public.papa_caliente_jugadores j set orden_circulacion=normalized.nuevo_orden
    from normalized where j.sala_id=p_sala and j.cedula=normalized.cedula;
    v_effect:=jsonb_build_object('resultado','secuencia_aleatoria','animacion','revolucion');

  elsif v_card.tarjeta_clave='eliminacion' then
    if coalesce(v_target.escudo_disponible,false) then
      update public.papa_caliente_jugadores set escudo_disponible=false
      where sala_id=p_sala and cedula=p_objetivo;
      v_effect:=jsonb_build_object('resultado','ataque_bloqueado','objetivo',p_objetivo,'animacion','escudo');
    elsif coalesce(v_target.reflejo_disponible,false) then
      update public.papa_caliente_jugadores
      set reflejo_disponible=false
      where sala_id=p_sala and cedula=p_objetivo;
      update public.papa_caliente_jugadores
      set exclusion_hasta_ronda=s.ronda
      where sala_id=p_sala and cedula=p_ced and estado='activo';
      v_effect:=jsonb_build_object('resultado','ataque_reflejado','objetivo',p_ced,'atacante',p_ced,'animacion','reflejo');
    else
      update public.papa_caliente_jugadores set exclusion_hasta_ronda=s.ronda
      where sala_id=p_sala and cedula=p_objetivo and estado='activo';
      v_effect:=jsonb_build_object('resultado','excluido_hasta_siguiente_ronda','objetivo',p_objetivo,'animacion','eliminacion');
    end if;

  elsif v_card.tarjeta_clave='pasar_turno' then
    v_next:=public.papa_caliente__avanzar(p_sala,p_objetivo);
    if coalesce((v_next->>'esperando')::boolean,false)
       or coalesce((v_next->>'finalizada')::boolean,false)
       or v_next->>'jugador_actual' is distinct from p_objetivo then
      raise exception 'No fue posible entregar la papa al participante seleccionado';
    end if;
    v_effect:=jsonb_build_object('resultado','turno_transferido','objetivo',p_objetivo,'animacion','pasar_turno');

  elsif v_card.tarjeta_clave='escudo' then
    update public.papa_caliente_jugadores set escudo_disponible=true
    where sala_id=p_sala and cedula=p_ced;
    v_effect:=jsonb_build_object('resultado','escudo_activado','animacion','escudo');

  elsif v_card.tarjeta_clave='reflejo' then
    update public.papa_caliente_jugadores set reflejo_disponible=true
    where sala_id=p_sala and cedula=p_ced;
    v_effect:=jsonb_build_object('resultado','reflejo_activado','animacion','reflejo');

  elsif v_card.tarjeta_clave='invisibilidad' then
    update public.papa_caliente_jugadores
    set invisibilidad_hasta=least(s.turno_vence_en,v_now+interval '30 seconds')
    where sala_id=p_sala and cedula=p_ced;
    v_effect:=jsonb_build_object('resultado','invisibilidad_activada','hasta',least(s.turno_vence_en,v_now+interval '30 seconds'),'animacion','invisibilidad');

  elsif v_card.tarjeta_clave='salvavidas' then
    update public.papa_caliente_jugadores set salvavidas_disponible=true
    where sala_id=p_sala and cedula=p_ced;
    v_effect:=jsonb_build_object('resultado','salvavidas_activado','animacion','salvavidas');

  elsif v_card.tarjeta_clave='tiempo_extra' then
    v_bonus:=least(60,greatest(0,60-coalesce(s.tiempo_extra_acumulado_segundos,0)));
    if v_bonus<=0 then raise exception 'La ronda ya alcanzó el máximo de 60 segundos extra'; end if;
    update public.papa_caliente_salas
    set turno_vence_en=turno_vence_en+make_interval(secs=>v_bonus),
        tiempo_extra_acumulado_segundos=coalesce(tiempo_extra_acumulado_segundos,0)+v_bonus,
        tiempo_actual=greatest(1,ceil(extract(epoch from (turno_vence_en+make_interval(secs=>v_bonus)-v_now)))::integer)
    where id=p_sala;
    v_effect:=jsonb_build_object('resultado','tiempo_global_ampliado','segundos',v_bonus,'animacion','tiempo_extra');

  elsif v_card.tarjeta_clave='congelar_reloj' then
    update public.papa_caliente_salas
    set turno_vence_en=turno_vence_en+interval '15 seconds',
        tiempo_actual=greatest(1,ceil(extract(epoch from (turno_vence_en+interval '15 seconds'-v_now)))::integer)
    where id=p_sala;
    update public.papa_caliente_turnos
    set vence_en=vence_en+interval '15 seconds'
    where id=s.turno_actual_id and estado='activo';
    v_effect:=jsonb_build_object('resultado','relojes_pausados','segundos',15,'animacion','congelar_reloj');

  elsif v_card.tarjeta_clave='a_toda_velocidad' then
    update public.papa_caliente_salas set proxima_penalizacion_segundos=10 where id=p_sala;
    v_effect:=jsonb_build_object('resultado','siguiente_turno_reducido','segundos',10,'animacion','a_toda_velocidad');

  elsif v_card.tarjeta_clave='intercambio' then
    update public.papa_caliente_jugadores set orden_circulacion=-2147483000
    where sala_id=p_sala and cedula=p_ced;
    update public.papa_caliente_jugadores set orden_circulacion=v_player.orden_circulacion
    where sala_id=p_sala and cedula=p_objetivo;
    update public.papa_caliente_jugadores set orden_circulacion=v_target.orden_circulacion
    where sala_id=p_sala and cedula=p_ced;
    v_effect:=jsonb_build_object('resultado','posiciones_intercambiadas','objetivo',p_objetivo,'animacion','intercambio');

  elsif v_card.tarjeta_clave='segunda_oportunidad' then
    update public.papa_caliente_jugadores set segunda_oportunidad_disponible=true
    where sala_id=p_sala and cedula=p_ced;
    v_effect:=jsonb_build_object('resultado','tercer_intento_habilitado','animacion','segunda_oportunidad');

  elsif v_card.tarjeta_clave='azar' then
    v_roll:=1+floor(random()*3)::integer;
    if v_roll=1 and coalesce(s.tiempo_extra_acumulado_segundos,0)<60 then
      v_bonus:=least(10,60-coalesce(s.tiempo_extra_acumulado_segundos,0));
      update public.papa_caliente_salas
      set turno_vence_en=turno_vence_en+make_interval(secs=>v_bonus),
          tiempo_extra_acumulado_segundos=coalesce(tiempo_extra_acumulado_segundos,0)+v_bonus,
          tiempo_actual=greatest(1,ceil(extract(epoch from (turno_vence_en+make_interval(secs=>v_bonus)-v_now)))::integer)
      where id=p_sala;
      v_effect:=jsonb_build_object('resultado','bonus_tiempo','segundos',v_bonus,'animacion','azar_tiempo');
    elsif v_roll=2 and not coalesce(v_player.escudo_disponible,false) then
      update public.papa_caliente_jugadores set escudo_disponible=true
      where sala_id=p_sala and cedula=p_ced;
      v_effect:=jsonb_build_object('resultado','escudo_sorpresa','animacion','azar_escudo');
    else
      update public.papa_caliente_jugadores set puntos_acumulados=puntos_acumulados+5
      where sala_id=p_sala and cedula=p_ced;
      v_effect:=jsonb_build_object('resultado','cinco_puntos_de_juego','puntos',5,'animacion','azar_puntos');
    end if;

  elsif v_card.tarjeta_clave='robo_de_carta' then
    select count(*) into v_hand_count from public.papa_caliente_tarjetas_inventario
    where sala_id=p_sala and jugador_cedula=p_ced and estado='disponible';
    if v_hand_count>=3 then raise exception 'Tu mano ya tiene tres cartas disponibles'; end if;
    select id into v_stolen from public.papa_caliente_tarjetas_inventario
    where sala_id=p_sala and jugador_cedula=p_objetivo and estado='disponible'
    order by random() limit 1 for update;
    if v_stolen is null then raise exception 'Ese participante no tiene cartas disponibles para robar'; end if;
    update public.papa_caliente_tarjetas_inventario
    set jugador_cedula=p_ced,origen='robo',ronda_asignada=s.ronda
    where id=v_stolen;
    v_effect:=jsonb_build_object('resultado','carta_robada','objetivo',p_objetivo,'animacion','robo_de_carta');

  elsif v_card.tarjeta_clave='doble_recompensa' then
    update public.papa_caliente_jugadores set doble_recompensa_disponible=true
    where sala_id=p_sala and cedula=p_ced;
    v_effect:=jsonb_build_object('resultado','proxima_respuesta_duplicada','animacion','doble_recompensa');

  elsif v_card.tarjeta_clave='regalo_sorpresa' then
    select count(*) into v_hand_count from public.papa_caliente_tarjetas_inventario
    where sala_id=p_sala and jugador_cedula=p_ced and estado='disponible';
    if v_hand_count>=3 then raise exception 'No tienes espacio en tu mano para recibir un regalo'; end if;
    select clave into v_new_key from public.papa_caliente_tarjetas_catalogo
    where activa order by random() limit 1;
    if v_new_key is null then raise exception 'No hay tarjetas activas para entregar como regalo'; end if;
    insert into public.papa_caliente_tarjetas_inventario
      (sala_id,jugador_cedula,tarjeta_clave,ronda_asignada,origen,estado)
    values(p_sala,p_ced,v_new_key,s.ronda,'regalo','disponible');
    v_effect:=jsonb_build_object('resultado','carta_regalada','tarjeta',v_new_key,'animacion','regalo_sorpresa');

  elsif v_card.tarjeta_clave='silencio' then
    update public.papa_caliente_jugadores
    set silencio_siguiente_turno=true,silencio_aplicado_turno_id=s.turno_actual_id
    where sala_id=p_sala and cedula=p_objetivo;
    v_effect:=jsonb_build_object('resultado','silencio_siguiente_turno','objetivo',p_objetivo,'animacion','silencio');
  end if;

  insert into public.papa_caliente_tarjetas_eventos
    (sala_id,jugador_cedula,tarjeta_clave,ronda,tipo_evento,datos)
  values(p_sala,p_ced,v_card.tarjeta_clave,s.ronda,'tarjeta_activada',
    jsonb_strip_nulls(v_effect||jsonb_build_object('objetivo',p_objetivo)));

  return jsonb_build_object('activada',true,'tarjeta',v_card.tarjeta_clave,
    'resultado',v_effect,'turno_actualizado',v_card.tarjeta_clave='pasar_turno');
end;
$function$;