-- Papa Caliente: circulación secuencial persistente y soporte de exclusiones temporales.
-- No se aplica automáticamente: requiere validación funcional y revisión SQL.

begin;

alter table public.papa_caliente_salas
  add column if not exists sentido_circulacion smallint not null default 1
    check (sentido_circulacion in (-1,1)),
  add column if not exists tiempo_extra_acumulado_segundos integer not null default 0
    check (tiempo_extra_acumulado_segundos between 0 and 60);

alter table public.papa_caliente_jugadores
  add column if not exists orden_circulacion integer,
  add column if not exists exclusion_hasta_ronda integer;

with ordenados as (
  select sala_id,cedula,
    row_number() over(partition by sala_id order by unido_en,cedula)::integer as orden
  from public.papa_caliente_jugadores
)
update public.papa_caliente_jugadores j
set orden_circulacion=o.orden
from ordenados o
where o.sala_id=j.sala_id and o.cedula=j.cedula
  and j.orden_circulacion is null;

create unique index if not exists papa_caliente_jugadores_orden_circulacion_uidx
  on public.papa_caliente_jugadores(sala_id,orden_circulacion)
  where orden_circulacion is not null;

create or replace function public.papa_caliente__asignar_orden_circulacion()
returns trigger
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
begin
  if new.orden_circulacion is null then
    select coalesce(max(orden_circulacion),0)+1
    into new.orden_circulacion
    from public.papa_caliente_jugadores
    where sala_id=new.sala_id;
  end if;
  return new;
end;
$$;

drop trigger if exists papa_caliente_orden_circulacion_insert
  on public.papa_caliente_jugadores;
create trigger papa_caliente_orden_circulacion_insert
before insert on public.papa_caliente_jugadores
for each row execute function public.papa_caliente__asignar_orden_circulacion();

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
  v_eligible integer;
  v_now timestamptz:=clock_timestamp();
  v_round_end timestamptz;
  v_turn_end timestamptz;
  v_new_round boolean:=false;
  v_turn_seconds integer;
  v_current_order integer;
  v_direction integer;
begin
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or s.estado<>'jugando' then
    return jsonb_build_object('estado','no_activa');
  end if;

  v_new_round:=s.turno_vence_en is null or s.turno_vence_en<=v_now;

  if v_new_round then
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
    and (exclusion_hasta_ronda is null or exclusion_hasta_ronda<v_round)
    and cedula<>case when v_new_round then '' else s.jugador_actual end;

  if not v_new_round and v_eligible=0 then
    return jsonb_build_object('esperando',true,'motivo','sin_siguiente_jugador_elegible',
      'ronda',s.ronda,'segundos_ronda',greatest(0,ceil(extract(epoch from (v_round_end-v_now)))::integer));
  end if;

  if not v_new_round and v_eligible=1 and v_active>1 then
    return jsonb_build_object('esperando',true,'motivo','un_solo_jugador_activo_por_tarjetas',
      'ronda',s.ronda,'segundos_ronda',greatest(0,ceil(extract(epoch from (v_round_end-v_now)))::integer));
  end if;

  if v_new_round then
    -- Al iniciar una ronda nueva expiran las exclusiones temporales de la ronda anterior.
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
    -- El pase automático por dos intentos fallidos conserva la selección aleatoria del servidor.
    select cedula into v_next
    from public.papa_caliente_jugadores
    where sala_id=p_sala and estado='activo'
      and (exclusion_hasta_ronda is null or exclusion_hasta_ronda<v_round)
      and (v_new_round or cedula<>s.jugador_actual)
    order by random()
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

  v_turn_end:=least(v_now+make_interval(secs=>greatest(1,coalesce(s.tiempo_respuesta_segundos,20))),v_round_end);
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
      tiempo_extra_acumulado_segundos=case when v_new_round then 0 else tiempo_extra_acumulado_segundos end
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
$$;

create or replace function public.papa_caliente_iniciar(p_ced text,p_clave text,p_sala uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare
  s public.papa_caliente_salas%rowtype;
  p text;
  v_now timestamptz:=clock_timestamp();
  v_round_end timestamptz;
  v_turn_end timestamptz;
  v_letter text;
  v_cat text;
  v_turn_id bigint;
  v_round_seconds integer;
  v_response_seconds integer;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or s.anfitrion_cedula<>p_ced then
    raise exception 'Solo el anfitrión puede iniciar la partida';
  end if;
  if s.estado<>'lobby' then raise exception 'La sala ya fue iniciada'; end if;
  if (select count(*) from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo')<2 then
    raise exception 'Se necesitan al menos dos jugadores';
  end if;
  if exists(select 1 from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo' and not listo) then
    raise exception 'Todos los participantes deben marcar que están listos';
  end if;

  with ordenados as (
    select cedula,row_number() over(order by unido_en,cedula)::integer as orden
    from public.papa_caliente_jugadores
    where sala_id=p_sala and estado='activo'
  )
  update public.papa_caliente_jugadores j
  set orden_circulacion=o.orden
  from ordenados o
  where j.sala_id=p_sala and j.cedula=o.cedula;

  select cedula into p
  from public.papa_caliente_jugadores
  where sala_id=p_sala and estado='activo'
  order by orden_circulacion limit 1;

  v_round_seconds:=greatest(30,least(300,coalesce(s.duracion_ronda_segundos,s.reloj_ronda_segundos,60)));
  v_response_seconds:=greatest(5,least(60,coalesce(s.tiempo_respuesta_segundos,20)));
  v_round_end:=v_now+make_interval(secs=>v_round_seconds);
  v_turn_end:=least(v_now+make_interval(secs=>v_response_seconds),v_round_end);
  v_letter:=substr('ABCDEFGHIJKLMNÑOPQRSTUVWXYZ',1+floor(random()*27)::integer,1);
  v_cat:=case when s.modo_aleatorio
    then s.categorias[1+floor(random()*array_length(s.categorias,1))::integer]
    else s.categorias[1] end;

  update public.papa_caliente_salas
  set estado='jugando',ronda=1,jugador_actual=p,
    turno_inicia_en=v_now,turno_vence_en=v_round_end,tiempo_actual=v_round_seconds,
    reloj_ronda_segundos=v_round_seconds,turno_actual_id=null,letra=v_letter,
    sentido_circulacion=1,tiempo_extra_acumulado_segundos=0
  where id=p_sala;

  insert into public.papa_caliente_turnos(sala_id,ronda,jugador_cedula,categoria,letra,segundos,inicia_en,vence_en)
  values(p_sala,1,p,v_cat,v_letter,v_response_seconds,v_now,v_turn_end)
  returning id into v_turn_id;

  update public.papa_caliente_salas set turno_actual_id=v_turn_id where id=p_sala;

  insert into public.papa_caliente_tarjetas_eventos
    (sala_id,jugador_cedula,ronda,tipo_evento,datos)
  values(p_sala,p,1,'inicio_secuencia',jsonb_build_object('sentido',1,'orden','unido_en'));

  return jsonb_build_object('iniciada',true,'jugador_actual',p,'letra',v_letter,
    'categoria',v_cat,'segundos_participacion',v_response_seconds,
    'segundos_ronda',v_round_seconds,'ronda',1,'sentido_circulacion',1);
end;
$$;

revoke all on function public.papa_caliente__asignar_orden_circulacion() from public,anon,authenticated;
revoke all on function public.papa_caliente__avanzar(uuid,text) from public,anon,authenticated;
revoke all on function public.papa_caliente_iniciar(text,text,uuid) from public,anon,authenticated;

grant execute on function public.papa_caliente_iniciar(text,text,uuid) to anon,authenticated;

commit;
