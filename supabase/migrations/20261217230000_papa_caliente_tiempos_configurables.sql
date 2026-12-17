-- Papa Caliente: la ronda es un minuto global; cada participación tiene su propio máximo de 20 segundos.
-- Las participaciones no se usan para determinar el cambio de ronda y un jugador puede participar varias veces.

alter table public.papa_caliente_salas
  add column if not exists reloj_ronda_segundos integer not null default 60,
  add column if not exists duracion_ronda_segundos integer not null default 60,
  add column if not exists tiempo_respuesta_segundos integer not null default 20;

alter table public.papa_caliente_turnos
  drop constraint if exists papa_caliente_turnos_sala_ronda_jugador_uidx;

drop index if exists public.papa_caliente_turnos_sala_ronda_jugador_uidx;
create index if not exists papa_caliente_turnos_sala_ronda_jugador_idx
  on public.papa_caliente_turnos(sala_id,ronda,jugador_cedula);

-- Cada ronda dura 60 segundos; el reloj individual se guarda en turnos.vence_en.
create or replace function public.papa_caliente__ajustar_reloj_respuesta()
returns trigger
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
begin
  if new.estado='respondido' and old.estado is distinct from new.estado then
    update public.papa_caliente_salas
    set turno_vence_en=turno_vence_en-interval '1 second',
        reloj_evento_id=reloj_evento_id+1,
        reloj_ajuste_segundos=-1,
        reloj_evento_en=clock_timestamp()
    where id=new.sala_id and estado='jugando';
  end if;
  return new;
end;
$$;

create or replace function public.papa_caliente__ajustar_reloj_eliminacion()
returns trigger
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
begin
  if old.estado='activo' and new.estado='eliminado' then
    update public.papa_caliente_salas
    set turno_vence_en=turno_vence_en-interval '2 seconds',
        reloj_evento_id=reloj_evento_id+1,
        reloj_ajuste_segundos=-2,
        reloj_evento_en=clock_timestamp()
    where id=new.sala_id and estado='jugando';
  end if;
  return new;
end;
$$;

-- Avanza una participación dentro del mismo minuto, o abre la siguiente ronda
-- exclusivamente cuando el vencimiento global de la ronda ya llegó.
create or replace function public.papa_caliente__avanzar(p_sala uuid,p_destino text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare
  s public.papa_caliente_salas%rowtype;
  t public.papa_caliente_turnos%rowtype;
  v_next text;
  v_round integer;
  v_letter text;
  v_cat text;
  v_turn_id bigint;
  v_active integer;
  v_now timestamptz:=clock_timestamp();
  v_round_end timestamptz;
  v_turn_end timestamptz;
  v_new_round boolean:=false;
  v_turn_seconds integer;
begin
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or s.estado<>'jugando' then
    return jsonb_build_object('estado','no_activa');
  end if;

  v_new_round:=s.turno_vence_en is null or s.turno_vence_en<=v_now;

  if v_new_round then
    -- El jugador que conserva la papa cuando se acaba el minuto queda eliminado.
    select * into t from public.papa_caliente_turnos where id=s.turno_actual_id for update;
    if found and t.estado in ('activo','respondido') then
      update public.papa_caliente_turnos set estado='expirado' where id=t.id;
      update public.papa_caliente_jugadores
      set estado='eliminado',eliminado_en=v_now
      where sala_id=p_sala and cedula=t.jugador_cedula and estado='activo';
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

  if v_new_round then
    v_round:=s.ronda+1;
    v_round_end:=v_now+make_interval(secs=>coalesce(s.duracion_ronda_segundos,60));
    select cedula into v_next
    from public.papa_caliente_jugadores
    where sala_id=p_sala and estado='activo'
    order by random() limit 1;
  else
    v_round:=s.ronda;
    v_round_end:=s.turno_vence_en;
    if p_destino is not null then
      select cedula into v_next
      from public.papa_caliente_jugadores
      where sala_id=p_sala and cedula=p_destino and estado='activo'
        and cedula<>s.jugador_actual;
      if v_next is null then raise exception 'Selecciona otro jugador que siga activo'; end if;
    else
      select cedula into v_next
      from public.papa_caliente_jugadores
      where sala_id=p_sala and estado='activo' and cedula<>s.jugador_actual
      order by random() limit 1;
    end if;
  end if;

  if v_next is null then
    perform public.papa_caliente__finalizar(p_sala);
    return jsonb_build_object('finalizada',true,'motivo','sin_siguiente_jugador');
  end if;

  v_letter:=substr('ABCDEFGHIJKLMNÑOPQRSTUVWXYZ',1+floor(random()*27)::integer,1);
  v_cat:=case when s.modo_aleatorio
    then s.categorias[1+floor(random()*array_length(s.categorias,1))::integer]
    else s.categorias[1+((v_round-1)%array_length(s.categorias,1))]
  end;

  v_turn_end:=least(v_now+make_interval(secs=>coalesce(s.tiempo_respuesta_segundos,20)),v_round_end);
  v_turn_seconds:=greatest(1,ceil(extract(epoch from (v_turn_end-v_now)))::integer);

  insert into public.papa_caliente_turnos(
    sala_id,ronda,jugador_cedula,categoria,letra,segundos,inicia_en,vence_en
  ) values (
    p_sala,v_round,v_next,v_cat,v_letter,v_turn_seconds,v_now,v_turn_end
  ) returning id into v_turn_id;

  update public.papa_caliente_salas
  set ronda=v_round,jugador_actual=v_next,turno_actual_id=v_turn_id,
      letra=v_letter,turno_inicia_en=v_now,
      turno_vence_en=v_round_end,tiempo_actual=s.duracion_ronda_segundos,reloj_ronda_segundos=s.duracion_ronda_segundos
  where id=p_sala;

  return jsonb_build_object(
    'ronda',v_round,'jugador_actual',v_next,'letra',v_letter,
    'categoria',v_cat,'segundos_participacion',v_turn_seconds,
    'segundos_ronda',greatest(0,ceil(extract(epoch from (v_round_end-v_now)))::integer),
    'turno_id',v_turn_id,'reloj_global',true,'nueva_ronda',v_new_round
  );
end;
$$;

create or replace function public.papa_caliente_iniciar(p_ced text,p_clave text,p_sala uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; p text; v_now timestamptz:=clock_timestamp();
  v_round_end timestamptz; v_turn_end timestamptz; v_letter text; v_cat text; v_turn_id bigint;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or s.anfitrion_cedula<>p_ced then raise exception 'Solo el anfitrión puede iniciar la partida'; end if;
  if s.estado<>'lobby' then raise exception 'La sala ya fue iniciada'; end if;
  if (select count(*) from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo')<2 then
    raise exception 'Se necesitan al menos dos jugadores';
  end if;
  if exists(select 1 from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo' and not listo) then
    raise exception 'Todos los participantes deben marcar que están listos';
  end if;
  select cedula into p from public.papa_caliente_jugadores
  where sala_id=p_sala and estado='activo' order by random() limit 1;

  v_round_end:=v_now+make_interval(secs=>coalesce(s.duracion_ronda_segundos,60));
  v_turn_end:=least(v_now+make_interval(secs=>coalesce(s.tiempo_respuesta_segundos,20)),v_round_end);
  v_letter:=substr('ABCDEFGHIJKLMNÑOPQRSTUVWXYZ',1+floor(random()*27)::integer,1);
  v_cat:=case when s.modo_aleatorio
    then s.categorias[1+floor(random()*array_length(s.categorias,1))::integer]
    else s.categorias[1] end;

  update public.papa_caliente_salas
  set estado='jugando',ronda=1,jugador_actual=p,
    turno_inicia_en=v_now,turno_vence_en=v_round_end,tiempo_actual=s.duracion_ronda_segundos,
    reloj_ronda_segundos=s.duracion_ronda_segundos,letra=v_letter
  where id=p_sala;

  insert into public.papa_caliente_turnos(sala_id,ronda,jugador_cedula,categoria,letra,segundos,inicia_en,vence_en)
  values(p_sala,1,p,v_cat,v_letter,greatest(1,ceil(extract(epoch from (v_turn_end-v_now)))::integer),v_now,v_turn_end)
  returning id into v_turn_id;
  update public.papa_caliente_salas set turno_actual_id=v_turn_id where id=p_sala;

  return jsonb_build_object('iniciada',true,'jugador_actual',p,'letra',v_letter,
    'categoria',v_cat,'segundos_participacion',greatest(1,ceil(extract(epoch from (v_turn_end-v_now)))::integer),'segundos_ronda',s.duracion_ronda_segundos,'ronda',1);
end;
$$;

create or replace function public.papa_caliente_responder(p_ced text,p_clave text,p_sala uuid,p_palabra text)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; t public.papa_caliente_turnos%rowtype;
  v_norm text; v_valid boolean:=false; v_label text; v_source text:='KINGO';
  v_lex_version text; v_elapsed bigint; v_points numeric(12,2); v_max integer;
begin
  perform public._user(p_ced,p_clave);
  perform pg_advisory_xact_lock(hashtext(p_sala::text),hashtext(p_ced));
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or s.estado<>'jugando' or s.jugador_actual<>p_ced then raise exception 'No es tu turno'; end if;
  select * into t from public.papa_caliente_turnos where id=s.turno_actual_id for update;
  if not found then raise exception 'No se encontró el turno actual'; end if;
  if clock_timestamp()>=s.turno_vence_en or clock_timestamp()>=t.vence_en then
    return jsonb_build_object('valida',false,'expirado',true,'mensaje','Se agotó el tiempo de la participación o de la ronda.');
  end if;
  if t.estado<>'activo' then raise exception 'Ya enviaste una palabra válida. Debes pasar la papa.'; end if;
  if length(btrim(coalesce(p_palabra,'')))<2 or length(btrim(p_palabra))>50
    or btrim(p_palabra) !~ '^[A-Za-zÁÉÍÓÚÜÑáéíóúüñ]{2,50}$' then
    return jsonb_build_object('valida',false,'mensaje','Escribe una sola palabra válida, de 2 a 50 letras y sin espacios ni signos.');
  end if;
  v_norm:=public.papa_caliente__normaliza(p_palabra);
  if position(public.papa_caliente__normaliza(t.letra) in v_norm)=0 then
    return jsonb_build_object('valida',false,'mensaje','La palabra debe contener la letra '||t.letra||' en cualquier posición.');
  end if;
  if exists(select 1 from public.papa_caliente_palabras_aprendidas where categoria=t.categoria and palabra_normalizada=v_norm and estado='retirada') then
    return jsonb_build_object('valida',false,'mensaje','Esta palabra fue retirada del banco comunitario tras una votación.');
  end if;
  select nombre into v_label from public.papa_caliente_categorias where clave=t.categoria;
  select exists(select 1 from public.papa_caliente_diccionario where categoria=t.categoria and palabra_normalizada=v_norm) into v_valid;
  if v_valid then
    v_source:='KINGO';
  else
    select exists(select 1 from public.papa_caliente_lexico_es l
      where l.palabra_normalizada=v_norm and exists(
        select 1 from public.papa_caliente_categoria_etiquetas ce
        where ce.categoria=t.categoria and ce.etiqueta=any(l.etiquetas))) into v_valid;
    if v_valid then
      v_source:='WIKCIONARIO_ES';
      select version_fuente into v_lex_version from public.papa_caliente_lexico_sync where id=true;
      insert into public.papa_caliente_diccionario(categoria,palabra,palabra_normalizada,creada_por,fuente)
      values(t.categoria,btrim(p_palabra),v_norm,'KINGO_AUTO','WIKCIONARIO_ES')
      on conflict(categoria,palabra_normalizada) do nothing;
    else
      select exists(select 1 from public.papa_caliente_palabras_aprendidas
        where categoria=t.categoria and palabra_normalizada=v_norm and estado='activa') into v_valid;
      if v_valid then v_source:='KINGO_COMUNIDAD'; end if;
    end if;
  end if;
  if not v_valid then
    return jsonb_build_object('valida',false,'mensaje','La palabra no está registrada para '||coalesce(v_label,'esta categoría')||' en el banco KINGO ni en la copia local temática de Wikcionario.');
  end if;

  v_elapsed:=greatest(0,floor(extract(epoch from (clock_timestamp()-t.inicia_en))*1000)::bigint);
  select puntos_maximos_respuesta into v_max from public.papa_caliente_config where id=true;
  v_points:=round(coalesce(v_max,10)::numeric * greatest(0::numeric,1-(v_elapsed::numeric/(greatest(1,t.segundos)::numeric*1000))),2);

  insert into public.papa_caliente_palabras_aprendidas(categoria,palabra_normalizada,palabra,fuente_validacion,aceptada_por,estado)
  values(t.categoria,v_norm,btrim(p_palabra),v_source,p_ced,'activa')
  on conflict(categoria,palabra_normalizada) do update
    set palabra=excluded.palabra,fuente_validacion=excluded.fuente_validacion,
        ultima_aceptacion_en=now(),aceptada_por=excluded.aceptada_por,estado='activa';

  insert into public.papa_caliente_respuestas(sala_id,turno_id,cedula,categoria,letra,palabra,palabra_normalizada,fuente_validacion,version_lexico)
  values(p_sala,t.id,p_ced,t.categoria,t.letra,btrim(p_palabra),v_norm,v_source,v_lex_version);

  update public.papa_caliente_turnos set estado='respondido',respondido_en=clock_timestamp(),
    palabra=btrim(p_palabra),palabra_normalizada=v_norm,puntos_obtenidos=v_points,tiempo_respuesta_ms=v_elapsed
  where id=t.id;
  update public.papa_caliente_jugadores set puntos_acumulados=puntos_acumulados+v_points,
    tiempo_respuesta_acumulado_ms=tiempo_respuesta_acumulado_ms+v_elapsed
  where sala_id=p_sala and cedula=p_ced;

  return jsonb_build_object('valida',true,'fuente',v_source,'puntos',v_points,
    'tiempo_ms',v_elapsed,'puntos_maximos',v_max,
    'mensaje','¡Correcto! Ganaste '||v_points||' puntos por responder en '||
      round(v_elapsed::numeric/1000,2)||' segundos. Pasa la papa antes de que termine tu participación de '||t.segundos||' segundos.');
end;
$$;

create or replace function public.papa_caliente_pasarpapa(p_ced text,p_clave text,p_sala uuid,p_destino text)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; t public.papa_caliente_turnos%rowtype;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or s.estado<>'jugando' or s.jugador_actual<>p_ced then
    raise exception 'No puedes pasar la papa en este momento';
  end if;
  select * into t from public.papa_caliente_turnos where id=s.turno_actual_id for update;
  if not found then raise exception 'No se encontró la participación actual'; end if;

  if clock_timestamp()>=s.turno_vence_en then
    return public.papa_caliente__avanzar(p_sala);
  end if;
  if clock_timestamp()>=t.vence_en then
    update public.papa_caliente_turnos set estado='expirado' where id=t.id and estado in ('activo','respondido');
    update public.papa_caliente_jugadores set estado='eliminado',eliminado_en=clock_timestamp()
      where sala_id=p_sala and cedula=p_ced and estado='activo';
    return public.papa_caliente__avanzar(p_sala);
  end if;
  if t.estado<>'respondido' then raise exception 'Primero debes enviar una palabra válida'; end if;
  if p_destino is null or p_destino=p_ced or not exists(
    select 1 from public.papa_caliente_jugadores
    where sala_id=p_sala and cedula=p_destino and estado='activo'
  ) then raise exception 'Selecciona cualquier otro jugador que siga activo'; end if;

  return public.papa_caliente__avanzar(p_sala,p_destino);
end;
$$;

create or replace function public.papa_caliente_estado(p_ced text,p_clave text,p_sala uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; t public.papa_caliente_turnos%rowtype;
  v_active integer:=0; v_eligible integer:=0; v_required integer:=2;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or not exists(select 1 from public.papa_caliente_jugadores where sala_id=p_sala and cedula=p_ced) then
    raise exception 'No tienes acceso a esta sala';
  end if;

  if s.estado='jugando' then
    select * into t from public.papa_caliente_turnos where id=s.turno_actual_id for update;
    if s.turno_vence_en is null or clock_timestamp()>=s.turno_vence_en then
      perform public.papa_caliente__avanzar(p_sala);
      select * into s from public.papa_caliente_salas where id=p_sala;
      select * into t from public.papa_caliente_turnos where id=s.turno_actual_id;
    elsif found and t.estado in ('activo','respondido') and clock_timestamp()>=t.vence_en then
      update public.papa_caliente_turnos set estado='expirado' where id=t.id;
      update public.papa_caliente_jugadores set estado='eliminado',eliminado_en=clock_timestamp()
        where sala_id=p_sala and cedula=t.jugador_cedula and estado='activo';
      perform public.papa_caliente__avanzar(p_sala);
      select * into s from public.papa_caliente_salas where id=p_sala;
      select * into t from public.papa_caliente_turnos where id=s.turno_actual_id;
    end if;
  else
    select * into t from public.papa_caliente_turnos where id=s.turno_actual_id;
  end if;

  select count(*) into v_active from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo';
  v_eligible:=greatest(0,v_active-1);
  v_required:=greatest(2,(v_eligible/2)+1);

  return jsonb_build_object(
    'sala',jsonb_build_object(
      'id',s.id,'codigo',s.codigo,'estado',s.estado,'anfitrion',s.anfitrion_cedula,
      'max_jugadores',s.max_jugadores,'ronda',s.ronda,'rondas_maximas',s.rondas_maximas,
      'jugador_actual',s.jugador_actual,'letra',s.letra,'vence_en',s.turno_vence_en,
      'vence_turno_en',t.vence_en,'tiempo_actual',s.duracion_ronda_segundos,
      'duracion_ronda_segundos',s.duracion_ronda_segundos,'tiempo_respuesta_segundos',s.tiempo_respuesta_segundos,
      'reloj_evento_id',s.reloj_evento_id,'reloj_ajuste_segundos',s.reloj_ajuste_segundos,
      'reloj_evento_en',s.reloj_evento_en,'reloj_servidor_en',clock_timestamp(),
      'categoria',coalesce((select nombre from public.papa_caliente_categorias where clave=t.categoria),t.categoria),
      'turno_estado',t.estado,'turno_id',t.id
    ),
    'jugadores',(select coalesce(jsonb_agg(jsonb_build_object(
      'cedula',j.cedula,'nombre',j.nombre,'estado',j.estado,'posicion',j.posicion,
      'listo',j.listo,'avatar_id',coalesce(u.avatar_id,'avatar_01'),'puntos',j.puntos_acumulados,
      'participaciones_ronda',(select count(*) from public.papa_caliente_turnos x
        where x.sala_id=p_sala and x.ronda=s.ronda and x.jugador_cedula=j.cedula)
    ) order by case when j.estado='activo' then 0 else 1 end,j.unido_en),'[]'::jsonb)
      from public.papa_caliente_jugadores j left join public.usuarios u on u.cedula=j.cedula
      where j.sala_id=p_sala),
    'resultados',(select coalesce(jsonb_agg(jsonb_build_object(
      'nombre',r.nombre,'posicion',r.posicion,'puntos',r.puntos,'puntuacion',r.puntuacion
    ) order by r.posicion),'[]'::jsonb) from public.papa_caliente_resultados r where r.sala_id=p_sala),
    'mi_turno',(s.jugador_actual=p_ced),
    'respuesta_aceptada',(t.jugador_cedula=p_ced and t.estado='respondido'),
    'puntos_ultima_respuesta',case when t.jugador_cedula=p_ced then t.puntos_obtenidos else null end,
    'palabra_actual',case when t.estado='respondido' then jsonb_build_object(
      'palabra',t.palabra,'cedula',t.jugador_cedula,
      'nombre',(select nombre from public.papa_caliente_jugadores where sala_id=p_sala and cedula=t.jugador_cedula),
      'votos',(select count(*) from public.papa_caliente_votos_palabra where turno_id=t.id),
      'votos_requeridos',v_required,
      'mi_voto',exists(select 1 from public.papa_caliente_votos_palabra where turno_id=t.id and votante_cedula=p_ced),
      'puede_votar',(s.estado='jugando' and s.jugador_actual<>p_ced and v_active>=3
        and clock_timestamp()<t.vence_en and clock_timestamp()<s.turno_vence_en)
    ) else null end
  );
end;
$$;

revoke all on function public.papa_caliente__avanzar(uuid,text) from public,anon,authenticated;
revoke all on function public.papa_caliente__ajustar_reloj_respuesta() from public,anon,authenticated;
revoke all on function public.papa_caliente__ajustar_reloj_eliminacion() from public,anon,authenticated;


-- La configuración de tiempos queda guardada como snapshot de la sala.
drop function if exists public.papa_caliente_crear_sala(text,text,text[],boolean,integer);
create function public.papa_caliente_crear_sala(
  p_ced text,
  p_clave text,
  p_categorias text[],
  p_aleatoria boolean,
  p_rondas integer,
  p_duracion_ronda_segundos integer,
  p_tiempo_respuesta_segundos integer
)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare v_max integer; v_code text; v_id uuid; v_name text; v_cats text[];
begin
  perform public._user(p_ced,p_clave);
  if p_rondas is null or p_rondas<1 or p_rondas>50 then
    raise exception 'La partida debe tener entre 1 y 50 rondas';
  end if;
  if p_duracion_ronda_segundos is null or p_duracion_ronda_segundos<30 or p_duracion_ronda_segundos>300 then
    raise exception 'La duración de cada ronda debe estar entre 30 y 300 segundos';
  end if;
  if p_tiempo_respuesta_segundos is null or p_tiempo_respuesta_segundos<5 or p_tiempo_respuesta_segundos>60 then
    raise exception 'El tiempo de respuesta debe estar entre 5 y 60 segundos';
  end if;
  select max_jugadores into v_max from public.papa_caliente_config where id=true;
  if coalesce(array_length(p_categorias,1),0)<1 then raise exception 'Selecciona al menos una categoría'; end if;
  select array_agg(clave order by clave) into v_cats from public.papa_caliente_categorias
    where activa and clave=any(p_categorias)
      and (creada_por is null or creada_por='ADMIN' or creada_por=p_ced);
  if coalesce(array_length(v_cats,1),0)<>coalesce(array_length(p_categorias,1),0) then
    raise exception 'Una o más categorías no están disponibles para tu sala';
  end if;
  select nombre into v_name from public.usuarios where cedula=p_ced;
  loop
    v_code:=upper(substr(encode(gen_random_bytes(5),'hex'),1,6));
    exit when not exists(select 1 from public.papa_caliente_salas where codigo=v_code);
  end loop;
  insert into public.papa_caliente_salas(
    codigo,anfitrion_cedula,categorias,modo_aleatorio,max_jugadores,
    premios_snapshot,tiempos_snapshot,rondas_maximas,
    duracion_ronda_segundos,tiempo_respuesta_segundos
  )
  select v_code,p_ced,v_cats,coalesce(p_aleatoria,false),v_max,premios,tiempos_segundos,p_rondas,
    p_duracion_ronda_segundos,p_tiempo_respuesta_segundos
  from public.papa_caliente_config where id=true returning id into v_id;
  insert into public.papa_caliente_jugadores(sala_id,cedula,nombre,listo)
  values(v_id,p_ced,coalesce(v_name,p_ced),true);
  return jsonb_build_object('id',v_id,'codigo',v_code,'max_jugadores',v_max,
    'rondas_maximas',p_rondas,'duracion_ronda_segundos',p_duracion_ronda_segundos,
    'tiempo_respuesta_segundos',p_tiempo_respuesta_segundos);
end;
$$;
grant execute on function public.papa_caliente_crear_sala(text,text,text[],boolean,integer,integer,integer) to public;
