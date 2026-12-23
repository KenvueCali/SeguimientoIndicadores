-- Papa Caliente: activar circulación secuencial persistente y efectos Reverso/Revolución.
-- El pase aleatorio tras dos intentos fallidos conserva su selección aleatoria en papa_caliente_pasarpapa.
-- No aplicar en producción sin validación PostgreSQL y multijugador.

begin;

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
    -- Avance ordinario: siguiente participante según el orden y sentido persistidos.
    -- El pase aleatorio por dos fallos no entra por esta rama: pasarpapa elige
    -- aleatoriamente en servidor y llama a esta función con p_destino explícito.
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

create or replace function public.papa_caliente_tarjeta_activar(
  p_ced text,
  p_clave text,
  p_sala uuid,
  p_tarjeta_id uuid,
  p_objetivo text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare
  s public.papa_caliente_salas%rowtype;
  v_card public.papa_caliente_tarjetas_inventario%rowtype;
  v_turn public.papa_caliente_turnos%rowtype;
  v_key text;
  v_effect jsonb;
  v_next jsonb;
  v_direction smallint;
  v_now timestamptz:=clock_timestamp();
begin
  perform public._user(p_ced,p_clave);

  select * into s
  from public.papa_caliente_salas
  where id=p_sala
  for update;

  if not found or s.estado<>'jugando' or not coalesce(s.tarjetas_habilitadas,false) then
    raise exception 'Las tarjetas no están habilitadas en esta partida';
  end if;
  if s.jugador_actual is distinct from p_ced then
    raise exception 'Solo quien tiene la papa puede activar una tarjeta';
  end if;
  if s.turno_vence_en is null or s.turno_vence_en<=v_now then
    raise exception 'El reloj global de la ronda ya terminó';
  end if;
  if s.turno_actual_id is null then
    raise exception 'No hay una participación activa';
  end if;

  select * into v_turn
  from public.papa_caliente_turnos
  where id=s.turno_actual_id and sala_id=p_sala
  for update;
  if not found or v_turn.jugador_cedula<>p_ced
     or v_turn.vence_en is null or v_turn.vence_en<=v_now
     or v_turn.estado not in ('activo','respondido') then
    raise exception 'Tu tiempo de participación ya terminó';
  end if;

  select i.* into v_card
  from public.papa_caliente_tarjetas_inventario i
  where i.id=p_tarjeta_id
    and i.sala_id=p_sala
    and i.jugador_cedula=p_ced
    and i.estado='disponible'
  for update;

  if not found then
    raise exception 'La tarjeta ya no está disponible en tu mano';
  end if;

  v_key:=v_card.tarjeta_clave;
  if v_key not in ('eliminacion','pasar_turno','reverso','revolucion') then
    raise exception 'Esta tarjeta todavía no tiene un efecto habilitado';
  end if;

  if v_key in ('eliminacion','pasar_turno') then
    if p_objetivo is null or p_objetivo=p_ced then
      raise exception 'Selecciona otro participante activo';
    end if;
    if not exists(
      select 1 from public.papa_caliente_jugadores
      where sala_id=p_sala and cedula=p_objetivo and estado='activo'
        and (exclusion_hasta_ronda is null or exclusion_hasta_ronda<s.ronda)
    ) then
      raise exception 'El objetivo ya no está activo o no puede participar en esta ronda';
    end if;
  elsif p_objetivo is not null then
    raise exception 'Esta tarjeta no requiere seleccionar un objetivo';
  end if;

  update public.papa_caliente_tarjetas_inventario
  set estado='usada',usada_en=v_now
  where id=v_card.id and estado='disponible';
  if not found then
    raise exception 'La tarjeta ya fue consumida';
  end if;

  if v_key='reverso' then
    update public.papa_caliente_salas
    set sentido_circulacion=case when sentido_circulacion=1 then -1 else 1 end
    where id=p_sala
    returning sentido_circulacion into v_direction;
    v_effect:=jsonb_build_object('resultado','sentido_invertido','sentido',v_direction,'animacion','reverso');

  elsif v_key='revolucion' then
    with shuffled as (
      select cedula,
        -row_number() over(order by gen_random_uuid(),cedula)::integer as nuevo_orden
      from public.papa_caliente_jugadores
      where sala_id=p_sala
    )
    update public.papa_caliente_jugadores j
    set orden_circulacion=shuffled.nuevo_orden
    from shuffled
    where j.sala_id=p_sala and j.cedula=shuffled.cedula;

    with normalized as (
      select cedula,
        row_number() over(order by abs(orden_circulacion),cedula)::integer as nuevo_orden
      from public.papa_caliente_jugadores
      where sala_id=p_sala
    )
    update public.papa_caliente_jugadores j
    set orden_circulacion=normalized.nuevo_orden
    from normalized
    where j.sala_id=p_sala and j.cedula=normalized.cedula;

    v_effect:=jsonb_build_object('resultado','secuencia_aleatoria','animacion','revolucion');

  elsif v_key='eliminacion' then
    update public.papa_caliente_jugadores
    set exclusion_hasta_ronda=s.ronda
    where sala_id=p_sala and cedula=p_objetivo and estado='activo';
    v_effect:=jsonb_build_object('resultado','excluido_hasta_siguiente_ronda','objetivo',p_objetivo,'animacion','eliminacion');

  elsif v_key='pasar_turno' then
    v_next:=public.papa_caliente__avanzar(p_sala,p_objetivo);
    if coalesce((v_next->>'esperando')::boolean,false)
       or coalesce((v_next->>'finalizada')::boolean,false)
       or v_next->>'jugador_actual' is distinct from p_objetivo then
      raise exception 'No fue posible entregar la papa al participante seleccionado';
    end if;
    v_effect:=jsonb_build_object('resultado','turno_transferido','objetivo',p_objetivo,'animacion','pasar_turno');
  end if;

  insert into public.papa_caliente_tarjetas_eventos
    (sala_id,jugador_cedula,tarjeta_clave,ronda,tipo_evento,datos)
  values(
    p_sala,p_ced,v_key,s.ronda,'tarjeta_activada',
    jsonb_strip_nulls(v_effect||jsonb_build_object('objetivo',p_objetivo))
  );

  return jsonb_build_object(
    'activada',true,'tarjeta',v_key,'resultado',v_effect,
    'turno_actualizado',v_key='pasar_turno'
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
as $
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
    -- El pase ordinario sigue la secuencia; el cliente no elige destinatario.
    if p_destino is not null then
      raise exception 'El pase ordinario sigue el orden de circulación';
    end if;
    return public.papa_caliente__avanzar(p_sala);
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
$;

revoke all on function public.papa_caliente_pasarpapa(text,text,uuid,text) from public,anon,authenticated;
grant execute on function public.papa_caliente_pasarpapa(text,text,uuid,text) to anon,authenticated;

commit;
