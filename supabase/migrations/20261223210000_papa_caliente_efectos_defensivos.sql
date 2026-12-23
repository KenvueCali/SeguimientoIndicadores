-- Esquema persistente necesario para las protecciones de esta migración.
alter table public.papa_caliente_jugadores
  add column if not exists escudo_disponible boolean not null default false,
  add column if not exists reflejo_disponible boolean not null default false,
  add column if not exists invisibilidad_hasta timestamptz,
  add column if not exists salvavidas_disponible boolean not null default false;

-- Papa Caliente: efectos defensivos y de supervivencia, validados en servidor.
-- Escudo y Reflejo interceptan Eliminación; Invisibilidad evita ser objetivo;
-- Salvavidas consume su protección al expirar el reloj global.

create or replace function public.papa_caliente__avanzar(p_sala uuid, p_destino text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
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
  v_saved_count integer:=0;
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
$function$;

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
as $function$
declare
  s public.papa_caliente_salas%rowtype;
  v_player public.papa_caliente_jugadores%rowtype;
  v_target public.papa_caliente_jugadores%rowtype;
  v_card public.papa_caliente_tarjetas_inventario%rowtype;
  v_effect jsonb;
  v_next jsonb;
  v_direction smallint;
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
    ('eliminacion','pasar_turno','reverso','revolucion','escudo','reflejo','invisibilidad','salvavidas') then
    raise exception 'Esta tarjeta todavía no tiene un efecto habilitado';
  end if;

  if v_card.tarjeta_clave in ('eliminacion','pasar_turno') then
    if p_objetivo is null or p_objetivo=p_ced then raise exception 'Selecciona otro participante activo'; end if;
    select * into v_target from public.papa_caliente_jugadores
    where sala_id=p_sala and cedula=p_objetivo and estado='activo'
      and (exclusion_hasta_ronda is null or exclusion_hasta_ronda<s.ronda)
    for update;
    if not found then raise exception 'El objetivo ya no está activo o no puede participar en esta ronda'; end if;
    if v_card.tarjeta_clave='eliminacion' and v_target.invisibilidad_hasta>v_now then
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
  end if;

  insert into public.papa_caliente_tarjetas_eventos
    (sala_id,jugador_cedula,tarjeta_clave,ronda,tipo_evento,datos)
  values(p_sala,p_ced,v_card.tarjeta_clave,s.ronda,'tarjeta_activada',
    jsonb_strip_nulls(v_effect||jsonb_build_object('objetivo',p_objetivo)));

  return jsonb_build_object('activada',true,'tarjeta',v_card.tarjeta_clave,
    'resultado',v_effect,'turno_actualizado',v_card.tarjeta_clave='pasar_turno');
end;
$function$;
