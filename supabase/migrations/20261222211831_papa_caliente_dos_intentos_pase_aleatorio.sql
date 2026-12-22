-- Papa Caliente: contar intentos incorrectos por participación y habilitar pase aleatorio seguro.
alter table public.papa_caliente_turnos
  add column if not exists intentos_incorrectos integer not null default 0;

alter table public.papa_caliente_turnos
  add constraint papa_caliente_turnos_intentos_incorrectos_check
  check (intentos_incorrectos between 0 and 2);

comment on column public.papa_caliente_turnos.intentos_incorrectos is
  'Intentos de respuesta incorrectos de esta participación; máximo 2 para habilitar el pase aleatorio.';

create or replace function public.papa_caliente_responder(
  p_ced text,
  p_clave text,
  p_sala uuid,
  p_palabra text
)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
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
    set intentos_incorrectos=least(coalesce(intentos_incorrectos,0)+1,2)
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
    set intentos_incorrectos=least(coalesce(intentos_incorrectos,0)+1,2)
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
    set intentos_incorrectos=least(coalesce(intentos_incorrectos,0)+1,2)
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
    set intentos_incorrectos=least(coalesce(intentos_incorrectos,0)+1,2)
    where id=t.id
    returning intentos_incorrectos into v_attempts;

    return jsonb_build_object(
      'valida',false,'intentos_incorrectos',v_attempts,
      'mensaje','La palabra no está registrada para '||coalesce(v_label,'esta categoría')||
        ' en el banco KINGO ni en la copia local temática de Wikcionario.'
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
    'intentos_incorrectos',coalesce(t.intentos_incorrectos,0),
    'mensaje','¡Correcto! Ganaste '||v_points||
      ' puntos por responder en '||round(v_elapsed::numeric/1000,2)||
      ' segundos. Pasa la papa antes de que termine tu participación de '||t.segundos||' segundos.'
  );
end;
$$;

create or replace function public.papa_caliente_pasarpapa(
  p_ced text,
  p_clave text,
  p_sala uuid,
  p_destino text
)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare
  s public.papa_caliente_salas%rowtype;
  t public.papa_caliente_turnos%rowtype;
  v_destino text;
begin
  perform public._user(p_ced,p_clave);

  select * into s
  from public.papa_caliente_salas
  where id=p_sala
  for update;

  if not found or s.estado<>'jugando' or s.jugador_actual<>p_ced then
    raise exception 'No puedes pasar la papa en este momento';
  end if;

  select * into t
  from public.papa_caliente_turnos
  where id=s.turno_actual_id
  for update;

  if not found then
    raise exception 'No se encontró la participación actual';
  end if;

  if clock_timestamp()>=s.turno_vence_en then
    return public.papa_caliente__avanzar(p_sala);
  end if;

  if clock_timestamp()>=t.vence_en then
    update public.papa_caliente_turnos
    set estado='expirado'
    where id=t.id and estado in ('activo','respondido');

    update public.papa_caliente_jugadores
    set estado='eliminado',eliminado_en=clock_timestamp()
    where sala_id=p_sala and cedula=p_ced and estado='activo';

    return public.papa_caliente__avanzar(p_sala);
  end if;

  if t.estado='respondido' then
    if p_destino is null or p_destino=p_ced or not exists(
      select 1
      from public.papa_caliente_jugadores
      where sala_id=p_sala and cedula=p_destino and estado='activo'
    ) then
      raise exception 'Selecciona cualquier otro jugador que siga activo';
    end if;

    v_destino:=p_destino;
  elsif t.estado='activo' and coalesce(t.intentos_incorrectos,0)>=2 then
    -- El destinatario se elige en el servidor; el cliente no puede manipularlo.
    select cedula into v_destino
    from public.papa_caliente_jugadores
    where sala_id=p_sala
      and estado='activo'
      and cedula<>p_ced
    order by random()
    limit 1;

    if v_destino is null then
      return jsonb_build_object(
        'pasado',false,
        'motivo','sin_jugadores_disponibles',
        'mensaje','No hay otro participante activo al cual pasar la papa.'
      );
    end if;
  else
    raise exception 'Necesitas dos intentos incorrectos para pasar la papa de forma aleatoria.';
  end if;

  return public.papa_caliente__avanzar(p_sala,v_destino);
end;
$$;

create or replace function public.papa_caliente_estado(
  p_ced text,
  p_clave text,
  p_sala uuid
)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare
  s public.papa_caliente_salas%rowtype;
  t public.papa_caliente_turnos%rowtype;
  v_active integer:=0;
  v_eligible integer:=0;
  v_required integer:=2;
begin
  perform public._user(p_ced,p_clave);

  select * into s
  from public.papa_caliente_salas
  where id=p_sala
  for update;

  if not found or not exists(
    select 1 from public.papa_caliente_jugadores
    where sala_id=p_sala and cedula=p_ced
  ) then
    raise exception 'No tienes acceso a esta sala';
  end if;

  if s.estado='jugando' then
    select * into t
    from public.papa_caliente_turnos
    where id=s.turno_actual_id
    for update;

    if s.turno_vence_en is null or clock_timestamp()>=s.turno_vence_en then
      perform public.papa_caliente__avanzar(p_sala);
      select * into s from public.papa_caliente_salas where id=p_sala;
      select * into t from public.papa_caliente_turnos where id=s.turno_actual_id;
    elsif found and t.estado in ('activo','respondido')
      and clock_timestamp()>=t.vence_en then
      update public.papa_caliente_turnos
      set estado='expirado'
      where id=t.id;

      update public.papa_caliente_jugadores
      set estado='eliminado',eliminado_en=clock_timestamp()
      where sala_id=p_sala and cedula=t.jugador_cedula and estado='activo';

      perform public.papa_caliente__avanzar(p_sala);
      select * into s from public.papa_caliente_salas where id=p_sala;
      select * into t from public.papa_caliente_turnos where id=s.turno_actual_id;
    end if;
  else
    select * into t
    from public.papa_caliente_turnos
    where id=s.turno_actual_id;
  end if;

  select count(*) into v_active
  from public.papa_caliente_jugadores
  where sala_id=p_sala and estado='activo';

  v_eligible:=greatest(0,v_active-1);
  v_required:=greatest(2,(v_eligible/2)+1);

  return jsonb_build_object(
    'sala',jsonb_build_object(
      'id',s.id,
      'codigo',s.codigo,
      'estado',s.estado,
      'anfitrion',s.anfitrion_cedula,
      'max_jugadores',s.max_jugadores,
      'ronda',s.ronda,
      'rondas_maximas',s.rondas_maximas,
      'jugador_actual',s.jugador_actual,
      'letra',s.letra,
      'vence_en',s.turno_vence_en,
      'vence_turno_en',t.vence_en,
      'tiempo_actual',s.duracion_ronda_segundos,
      'duracion_ronda_segundos',s.duracion_ronda_segundos,
      'tiempo_respuesta_segundos',s.tiempo_respuesta_segundos,
      'reloj_evento_id',s.reloj_evento_id,
      'reloj_ajuste_segundos',s.reloj_ajuste_segundos,
      'reloj_evento_en',s.reloj_evento_en,
      'reloj_servidor_en',clock_timestamp(),
      'categoria',coalesce(
        (select nombre from public.papa_caliente_categorias where clave=t.categoria),
        t.categoria
      ),
      'turno_estado',t.estado,
      'turno_id',t.id
    ),
    'jugadores',(
      select coalesce(
        jsonb_agg(jsonb_build_object(
          'cedula',j.cedula,
          'nombre',j.nombre,
          'estado',j.estado,
          'posicion',j.posicion,
          'listo',j.listo,
          'avatar_id',coalesce(u.avatar_id,'avatar_01'),
          'puntos',j.puntos_acumulados,
          'participaciones_ronda',(
            select count(*) from public.papa_caliente_turnos x
            where x.sala_id=p_sala and x.ronda=s.ronda and x.jugador_cedula=j.cedula
          )
        ) order by case when j.estado='activo' then 0 else 1 end,j.unido_en),
        '[]'::jsonb
      )
      from public.papa_caliente_jugadores j
      left join public.usuarios u on u.cedula=j.cedula
      where j.sala_id=p_sala
    ),
    'resultados',(
      select coalesce(
        jsonb_agg(jsonb_build_object(
          'nombre',r.nombre,
          'posicion',r.posicion,
          'puntos',r.puntos,
          'puntuacion',r.puntuacion
        ) order by r.posicion),
        '[]'::jsonb
      )
      from public.papa_caliente_resultados r
      where r.sala_id=p_sala
    ),
    'mi_turno',(s.jugador_actual=p_ced),
    'respuesta_aceptada',(t.jugador_cedula=p_ced and t.estado='respondido'),
    'intentos_incorrectos',case
      when t.jugador_cedula=p_ced then coalesce(t.intentos_incorrectos,0)
      else 0
    end,
    'puede_pasar_aleatorio',(
      t.jugador_cedula=p_ced
      and t.estado='activo'
      and coalesce(t.intentos_incorrectos,0)>=2
      and clock_timestamp()<t.vence_en
      and clock_timestamp()<s.turno_vence_en
    ),
    'puntos_ultima_respuesta',case
      when t.jugador_cedula=p_ced then t.puntos_obtenidos
      else null
    end,
    'palabra_actual',case when t.estado='respondido' then jsonb_build_object(
      'palabra',t.palabra,
      'cedula',t.jugador_cedula,
      'nombre',(
        select nombre from public.papa_caliente_jugadores
        where sala_id=p_sala and cedula=t.jugador_cedula
      ),
      'votos',(
        select count(*) from public.papa_caliente_votos_palabra where turno_id=t.id
      ),
      'votos_requeridos',v_required,
      'mi_voto',exists(
        select 1 from public.papa_caliente_votos_palabra
        where turno_id=t.id and votante_cedula=p_ced
      ),
      'puede_votar',(
        s.estado='jugando' and s.jugador_actual<>p_ced and v_active>=3
        and clock_timestamp()<t.vence_en and clock_timestamp()<s.turno_vence_en
      )
    ) else null end
  );
end;
$$;
