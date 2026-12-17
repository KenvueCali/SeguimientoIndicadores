-- Papa Caliente: separar ronda de participación y puntuar por velocidad.
alter table public.papa_caliente_config
  add column if not exists puntos_maximos_respuesta integer not null default 10
  check (puntos_maximos_respuesta between 1 and 1000);

alter table public.papa_caliente_salas
  add column if not exists turno_actual_id bigint;

alter table public.papa_caliente_jugadores
  add column if not exists puntos_acumulados numeric(12,2) not null default 0,
  add column if not exists tiempo_respuesta_acumulado_ms bigint not null default 0;

alter table public.papa_caliente_turnos
  add column if not exists puntos_obtenidos numeric(12,2) not null default 0,
  add column if not exists tiempo_respuesta_ms bigint;

alter table public.papa_caliente_resultados
  add column if not exists puntuacion numeric(12,2) not null default 0,
  add column if not exists tiempo_respuesta_acumulado_ms bigint not null default 0;

alter table public.papa_caliente_salas
  drop constraint if exists papa_caliente_salas_rondas_maximas_check;
alter table public.papa_caliente_turnos
  drop constraint if exists papa_caliente_turnos_sala_id_ronda_key;

-- Conserva el turno visible en salas que estuvieran activas al desplegar.
update public.papa_caliente_salas s set turno_actual_id=(
  select t.id from public.papa_caliente_turnos t
  where t.sala_id=s.id and t.ronda=s.ronda
  order by t.id desc limit 1
) where s.estado='jugando' and s.turno_actual_id is null;

create unique index if not exists papa_caliente_turnos_sala_ronda_jugador_uidx
  on public.papa_caliente_turnos(sala_id,ronda,jugador_cedula);
create index if not exists papa_caliente_turnos_sala_ronda_estado_idx
  on public.papa_caliente_turnos(sala_id,ronda,estado);

-- Cada llamada elige un jugador que aún no ha participado en esta ronda.
-- Si todos los activos ya participaron, cierra la ronda y abre la siguiente.
create or replace function public.papa_caliente__avanzar(p_sala uuid,p_destino text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare
  s public.papa_caliente_salas%rowtype;
  v_next text;
  v_round integer;
  v_sec integer;
  v_letter text;
  v_cat text;
  v_turn_id bigint;
  v_active integer;
begin
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or s.estado <> 'jugando' then
    return jsonb_build_object('estado','no_activa');
  end if;

  select count(*) into v_active
  from public.papa_caliente_jugadores
  where sala_id=p_sala and estado='activo';

  if v_active <= 1 then
    perform public.papa_caliente__finalizar(p_sala);
    return jsonb_build_object('finalizada',true,'motivo','un_solo_jugador');
  end if;

  select j.cedula into v_next
  from public.papa_caliente_jugadores j
  where j.sala_id=p_sala and j.estado='activo'
    and (p_destino is null or j.cedula=p_destino)
    and not exists (
      select 1 from public.papa_caliente_turnos t
      where t.sala_id=p_sala and t.ronda=s.ronda and t.jugador_cedula=j.cedula
    )
  order by random()
  limit 1;

  v_round := s.ronda;
  if v_next is null then
    if s.ronda >= s.rondas_maximas then
      perform public.papa_caliente__finalizar(p_sala);
      return jsonb_build_object('finalizada',true,'motivo','rondas_completadas');
    end if;
    v_round := s.ronda + 1;
    select j.cedula into v_next
    from public.papa_caliente_jugadores j
    where j.sala_id=p_sala and j.estado='activo'
      and (p_destino is null or j.cedula=p_destino)
    order by random()
    limit 1;
  end if;

  if v_next is null then
    perform public.papa_caliente__finalizar(p_sala);
    return jsonb_build_object('finalizada',true);
  end if;

  v_sec := coalesce(s.tiempos_snapshot[least(v_round,array_length(s.tiempos_snapshot,1))],5);
  v_letter := substr('ABCDEFGHIJKLMNÑOPQRSTUVWXYZ',1+floor(random()*27)::integer,1);
  v_cat := case when s.modo_aleatorio
    then s.categorias[1+floor(random()*array_length(s.categorias,1))::integer]
    else s.categorias[1+((v_round-1)%array_length(s.categorias,1))]
  end;

  insert into public.papa_caliente_turnos(
    sala_id,ronda,jugador_cedula,categoria,letra,segundos,inicia_en,vence_en
  ) values (
    p_sala,v_round,v_next,v_cat,v_letter,v_sec,now(),now()+make_interval(secs=>v_sec)
  ) returning id into v_turn_id;

  update public.papa_caliente_salas
  set ronda=v_round,jugador_actual=v_next,turno_actual_id=v_turn_id,
      letra=v_letter,turno_inicia_en=now(),
      turno_vence_en=now()+make_interval(secs=>v_sec),tiempo_actual=v_sec
  where id=p_sala;

  return jsonb_build_object(
    'ronda',v_round,'jugador_actual',v_next,'letra',v_letter,
    'categoria',v_cat,'segundos',v_sec,'turno_id',v_turn_id
  );
end;
$$;

create or replace function public.papa_caliente_iniciar(p_ced text,p_clave text,p_sala uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; p text; v_sec integer;
  v_letter text; v_cat text; v_turn_id bigint;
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
  v_sec:=coalesce(s.tiempos_snapshot[1],15);
  v_letter:=substr('ABCDEFGHIJKLMNÑOPQRSTUVWXYZ',1+floor(random()*27)::integer,1);
  v_cat:=case when s.modo_aleatorio
    then s.categorias[1+floor(random()*array_length(s.categorias,1))::integer]
    else s.categorias[1] end;
  update public.papa_caliente_salas set estado='jugando',ronda=1,jugador_actual=p,
    turno_inicia_en=now(),turno_vence_en=now()+make_interval(secs=>v_sec),tiempo_actual=v_sec,
    letra=v_letter where id=p_sala;
  insert into public.papa_caliente_turnos(sala_id,ronda,jugador_cedula,categoria,letra,segundos,inicia_en,vence_en)
  values(p_sala,1,p,v_cat,v_letter,v_sec,now(),now()+make_interval(secs=>v_sec))
  returning id into v_turn_id;
  update public.papa_caliente_salas set turno_actual_id=v_turn_id where id=p_sala;
  return jsonb_build_object('iniciada',true,'jugador_actual',p,'letra',v_letter,'categoria',v_cat,'segundos',v_sec,'ronda',1);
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
  if clock_timestamp()>=t.vence_en then
    return jsonb_build_object('valida',false,'expirado',true,'mensaje','Se agotó el tiempo.');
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
      round(v_elapsed::numeric/1000,2)||' segundos. Pasa la papa antes de que termine el tiempo.');
end;
$$;

create or replace function public.papa_caliente_pasarpapa(p_ced text,p_clave text,p_sala uuid,p_destino text)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; t public.papa_caliente_turnos%rowtype;
  v_next jsonb;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or s.estado<>'jugando' or s.jugador_actual<>p_ced then
    raise exception 'No puedes pasar la papa en este momento';
  end if;
  select * into t from public.papa_caliente_turnos where id=s.turno_actual_id for update;
  if t.estado<>'respondido' then raise exception 'Primero debes enviar una palabra válida'; end if;
  if clock_timestamp()>=t.vence_en then raise exception 'El tiempo de tu turno terminó'; end if;
  if p_destino is null then
    if exists(select 1 from public.papa_caliente_jugadores j
      where j.sala_id=p_sala and j.estado='activo' and j.cedula<>p_ced
        and not exists(select 1 from public.papa_caliente_turnos x
          where x.sala_id=p_sala and x.ronda=s.ronda and x.jugador_cedula=j.cedula)) then
      raise exception 'Selecciona un jugador que aún no haya participado en esta ronda';
    end if;
  elsif not exists(
    select 1 from public.papa_caliente_jugadores j
    where j.sala_id=p_sala and j.cedula=p_destino and j.estado='activo'
      and j.cedula<>p_ced
      and not exists(select 1 from public.papa_caliente_turnos x
        where x.sala_id=p_sala and x.ronda=s.ronda and x.jugador_cedula=j.cedula)
  ) then raise exception 'Selecciona un jugador activo que aún no haya participado en esta ronda'; end if;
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
    if found and t.estado in ('activo','respondido') and clock_timestamp()>=t.vence_en then
      update public.papa_caliente_jugadores set estado='eliminado',eliminado_en=clock_timestamp()
      where sala_id=p_sala and cedula=t.jugador_cedula and estado='activo';
      update public.papa_caliente_turnos set estado='expirado' where id=t.id;
      perform public.papa_caliente__avanzar(p_sala);
      select * into s from public.papa_caliente_salas where id=p_sala;
      select * into t from public.papa_caliente_turnos where id=s.turno_actual_id;
    end if;
  end if;
  select count(*) into v_active from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo';
  v_eligible:=greatest(0,v_active-1);
  v_required:=greatest(2,(v_eligible/2)+1);
  return jsonb_build_object(
    'sala',jsonb_build_object('id',s.id,'codigo',s.codigo,'estado',s.estado,'anfitrion',s.anfitrion_cedula,
      'max_jugadores',s.max_jugadores,'ronda',s.ronda,'rondas_maximas',s.rondas_maximas,
      'jugador_actual',s.jugador_actual,'letra',s.letra,'vence_en',s.turno_vence_en,
      'tiempo_actual',s.tiempo_actual,'categoria',coalesce((select nombre from public.papa_caliente_categorias where clave=t.categoria),t.categoria),
      'turno_estado',t.estado,'turno_id',t.id),
    'jugadores',(select coalesce(jsonb_agg(jsonb_build_object('cedula',j.cedula,'nombre',j.nombre,'estado',j.estado,
      'posicion',j.posicion,'listo',j.listo,'avatar_id',coalesce(u.avatar_id,'avatar_01'),
      'puntos',j.puntos_acumulados,
      'participo_ronda',(s.estado='jugando' and exists(select 1 from public.papa_caliente_turnos x
        where x.sala_id=p_sala and x.ronda=s.ronda and x.jugador_cedula=j.cedula)))
      order by case when j.estado='activo' then 0 else 1 end,j.unido_en),'[]'::jsonb)
      from public.papa_caliente_jugadores j left join public.usuarios u on u.cedula=j.cedula where j.sala_id=p_sala),
    'resultados',(select coalesce(jsonb_agg(jsonb_build_object('nombre',r.nombre,'posicion',r.posicion,
      'puntos',r.puntos,'puntuacion',r.puntuacion) order by r.posicion),'[]'::jsonb)
      from public.papa_caliente_resultados r where r.sala_id=p_sala),
    'mi_turno',(s.jugador_actual=p_ced),
    'respuesta_aceptada',(t.jugador_cedula=p_ced and t.estado='respondido'),
    'puntos_ultima_respuesta',case when t.jugador_cedula=p_ced then t.puntos_obtenidos else null end,
    'palabra_actual',case when t.estado='respondido' then jsonb_build_object(
      'palabra',t.palabra,'cedula',t.jugador_cedula,
      'nombre',(select nombre from public.papa_caliente_jugadores where sala_id=p_sala and cedula=t.jugador_cedula),
      'votos',(select count(*) from public.papa_caliente_votos_palabra where turno_id=t.id),
      'votos_requeridos',v_required,
      'mi_voto',exists(select 1 from public.papa_caliente_votos_palabra where turno_id=t.id and votante_cedula=p_ced),
      'puede_votar',(s.estado='jugando' and s.jugador_actual<>p_ced and v_active>=3 and clock_timestamp()<t.vence_en)
    ) else null end
  );
end;
$$;

create or replace function public.papa_caliente_votar_palabra(p_ced text,p_clave text,p_sala uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; t public.papa_caliente_turnos%rowtype;
  v_active integer; v_required integer; v_votes integer;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or s.estado<>'jugando' then raise exception 'La partida no está en curso'; end if;
  select * into t from public.papa_caliente_turnos where id=s.turno_actual_id for update;
  if t.estado<>'respondido' or clock_timestamp()>=t.vence_en then raise exception 'No hay una palabra disponible para votar'; end if;
  if t.jugador_cedula=p_ced then raise exception 'No puedes votar tu propia palabra'; end if;
  if not exists(select 1 from public.papa_caliente_jugadores where sala_id=p_sala and cedula=p_ced and estado='activo') then
    raise exception 'Solo los jugadores activos pueden votar';
  end if;
  select count(*) into v_active from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo';
  if v_active<3 then raise exception 'Se necesitan al menos 3 jugadores activos para impugnar una palabra'; end if;
  v_required:=greatest(2,((v_active-1)/2)+1);
  insert into public.papa_caliente_votos_palabra(sala_id,turno_id,votante_cedula,jugador_reportado_cedula)
  values(p_sala,t.id,p_ced,t.jugador_cedula) on conflict(turno_id,votante_cedula) do nothing;
  if not found then raise exception 'Ya registraste tu voto para esta palabra'; end if;
  select count(*) into v_votes from public.papa_caliente_votos_palabra where turno_id=t.id;
  if v_votes>=v_required then
    update public.papa_caliente_palabras_aprendidas set estado='retirada'
      where categoria=t.categoria and palabra_normalizada=t.palabra_normalizada;
    update public.papa_caliente_turnos set estado='cancelado' where id=t.id;
    update public.papa_caliente_jugadores set estado='eliminado',eliminado_en=clock_timestamp()
      where sala_id=p_sala and cedula=t.jugador_cedula and estado='activo';
    perform public.papa_caliente__avanzar(p_sala);
    return jsonb_build_object('registrado',true,'retirada',true,'eliminado',t.jugador_cedula,
      'votos',v_votes,'votos_requeridos',v_required,'mensaje','La mayoría impugnó la palabra. El jugador queda eliminado.');
  end if;
  return jsonb_build_object('registrado',true,'retirada',false,'votos',v_votes,
    'votos_requeridos',v_required,'mensaje','Voto registrado. Se necesita la mayoría para retirar la palabra.');
end;
$$;

create or replace function public.papa_caliente__finalizar(p_sala uuid)
returns void
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; r record; v_pos integer:=0; v_prize integer;
begin
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or s.estado='finalizada' then return; end if;
  update public.papa_caliente_salas set estado='finalizada',finalizada_en=now(),
    jugador_actual=null,turno_vence_en=null,turno_actual_id=null where id=p_sala;

  for r in
    select j.cedula,j.nombre,j.puntos_acumulados,j.tiempo_respuesta_acumulado_ms,j.unido_en
    from public.papa_caliente_jugadores j
    where j.sala_id=p_sala
    order by j.puntos_acumulados desc,j.tiempo_respuesta_acumulado_ms asc,j.unido_en asc
  loop
    v_pos:=v_pos+1;
    v_prize:=coalesce(s.premios_snapshot[v_pos],0);
    insert into public.papa_caliente_resultados(
      sala_id,cedula,nombre,posicion,puntos,puntuacion,tiempo_respuesta_acumulado_ms
    ) values(
      p_sala,r.cedula,r.nombre,v_pos,v_prize,r.puntos_acumulados,r.tiempo_respuesta_acumulado_ms
    )
    on conflict(sala_id,cedula) do nothing;

    if v_prize>0 and not exists(
      select 1 from public.ajustes_puntos_admin
      where cedula=r.cedula and categoria='sala_juegos'
        and motivo='Papa Caliente · Sala '||s.codigo
    ) then
      insert into public.ajustes_puntos_admin(cedula,categoria,puntos,motivo,mes,creado_por)
      values(r.cedula,'sala_juegos',v_prize,'Papa Caliente · Sala '||s.codigo,
        to_char(now() at time zone 'America/Bogota','YYYY-MM'),'KINGO');
    end if;
    update public.papa_caliente_jugadores set posicion=v_pos
    where sala_id=p_sala and cedula=r.cedula;
  end loop;
end;
$$;

create or replace function public.papa_caliente_crear_sala(
  p_ced text,p_clave text,p_categorias text[],p_aleatoria boolean default false,p_rondas integer default 10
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
    premios_snapshot,tiempos_snapshot,rondas_maximas
  )
  select v_code,p_ced,v_cats,coalesce(p_aleatoria,false),v_max,premios,tiempos_segundos,p_rondas
  from public.papa_caliente_config where id=true returning id into v_id;
  insert into public.papa_caliente_jugadores(sala_id,cedula,nombre,listo)
  values(v_id,p_ced,coalesce(v_name,p_ced),true);
  return jsonb_build_object('id',v_id,'codigo',v_code,'max_jugadores',v_max,'rondas_maximas',p_rondas);
end;
$$;

-- La escala máxima se controla desde administración con un RPC versionado,
-- conservando intacta la firma que consumen las versiones anteriores del cliente.
create or replace function public.papa_caliente_admin_guardar_v2(
  p_admin text,p_max integer,p_tiempos integer[],p_premios integer[],p_puntos_maximos integer
)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
begin
  perform public._admin(p_admin);
  if p_max is null or p_max<2 then raise exception 'El máximo debe ser de al menos 2 jugadores'; end if;
  if coalesce(array_length(p_tiempos,1),0)<1 or array_length(p_tiempos,1)>20
    or exists(select 1 from unnest(p_tiempos) as t(segundos) where t.segundos<3 or t.segundos>120) then
    raise exception 'Configura entre 1 y 20 tiempos, de 3 a 120 segundos';
  end if;
  if coalesce(array_length(p_premios,1),0)<>3
    or exists(select 1 from unnest(p_premios) as t(puntos) where t.puntos<0 or t.puntos>100000) then
    raise exception 'Configura exactamente tres premios entre 0 y 100.000 puntos';
  end if;
  if p_puntos_maximos is null or p_puntos_maximos<1 or p_puntos_maximos>1000 then
    raise exception 'Los puntos máximos deben estar entre 1 y 1.000';
  end if;
  update public.papa_caliente_config set max_jugadores=p_max,tiempos_segundos=p_tiempos,
    premios=p_premios,puntos_maximos_respuesta=p_puntos_maximos,actualizado_en=now()
  where id=true;
  return jsonb_build_object('guardado',true,'max_jugadores',p_max,'tiempos',p_tiempos,
    'premios',p_premios,'puntos_maximos_respuesta',p_puntos_maximos);
end;
$$;

create or replace function public.papa_caliente_admin_estado(p_admin text)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare c public.papa_caliente_config%rowtype;
begin
  perform public._admin(p_admin);
  select * into c from public.papa_caliente_config where id=true;
  return jsonb_build_object(
    'max_jugadores',c.max_jugadores,'tiempos',c.tiempos_segundos,'premios',c.premios,
    'puntos_maximos_respuesta',c.puntos_maximos_respuesta,
    'lexico',(select jsonb_build_object('fuente',fuente,'version',version_fuente,
      'palabras',palabras_cargadas,'sincronizado_en',sincronizado_en,'licencia',licencia)
      from public.papa_caliente_lexico_sync where id=true),
    'categorias',(select coalesce(jsonb_agg(jsonb_build_object(
      'clave',x.clave,'nombre',x.nombre,'tipo',x.tipo,'activa',x.activa,
      'palabras',(select count(*) from public.papa_caliente_diccionario d where d.categoria=x.clave),
      'etiquetas',(select coalesce(jsonb_agg(e.etiqueta order by e.etiqueta),'[]'::jsonb)
        from public.papa_caliente_categoria_etiquetas e where e.categoria=x.clave)
    ) order by x.nombre),'[]'::jsonb) from public.papa_caliente_categorias x)
  );
end;
$$;

revoke all on function public.papa_caliente__avanzar(uuid,text) from public, anon, authenticated;
