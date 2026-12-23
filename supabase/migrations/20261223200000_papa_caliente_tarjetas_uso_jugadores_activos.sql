-- Permite que cualquier participante activo use sus tarjetas, sin exigir que tenga la papa.
-- Se conserva la validación de sala, reloj global, inventario, objetivo y una tarjeta por ronda.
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
  v_card public.papa_caliente_tarjetas_inventario%rowtype;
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
  if s.turno_vence_en is null or s.turno_vence_en<=v_now then
    raise exception 'El reloj global de la ronda ya terminó';
  end if;

  select * into v_player
  from public.papa_caliente_jugadores
  where sala_id=p_sala and cedula=p_ced
  for update;
  if not found or v_player.estado<>'activo'
     or (v_player.exclusion_hasta_ronda is not null and v_player.exclusion_hasta_ronda>=s.ronda) then
    raise exception 'Solo los participantes activos y habilitados pueden usar tarjetas';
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

  if exists(
    select 1 from public.papa_caliente_tarjetas_eventos
    where sala_id=p_sala and jugador_cedula=p_ced
      and ronda=s.ronda and tipo_evento='tarjeta_activada'
  ) then
    raise exception 'Ya utilizaste una tarjeta durante esta ronda';
  end if;

  if v_card.tarjeta_clave not in ('eliminacion','pasar_turno','reverso','revolucion') then
    raise exception 'Esta tarjeta todavía no tiene un efecto habilitado';
  end if;

  if v_card.tarjeta_clave in ('eliminacion','pasar_turno') then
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

  if v_card.tarjeta_clave='reverso' then
    update public.papa_caliente_salas
    set sentido_circulacion=case when sentido_circulacion=1 then -1 else 1 end
    where id=p_sala
    returning sentido_circulacion into v_direction;
    v_effect:=jsonb_build_object('resultado','sentido_invertido','sentido',v_direction,'animacion','reverso');

  elsif v_card.tarjeta_clave='revolucion' then
    with shuffled as (
      select cedula,-row_number() over(order by gen_random_uuid(),cedula)::integer as nuevo_orden
      from public.papa_caliente_jugadores where sala_id=p_sala
    )
    update public.papa_caliente_jugadores j
    set orden_circulacion=shuffled.nuevo_orden
    from shuffled where j.sala_id=p_sala and j.cedula=shuffled.cedula;

    with normalized as (
      select cedula,row_number() over(order by abs(orden_circulacion),cedula)::integer as nuevo_orden
      from public.papa_caliente_jugadores where sala_id=p_sala
    )
    update public.papa_caliente_jugadores j
    set orden_circulacion=normalized.nuevo_orden
    from normalized where j.sala_id=p_sala and j.cedula=normalized.cedula;

    v_effect:=jsonb_build_object('resultado','secuencia_aleatoria','animacion','revolucion');

  elsif v_card.tarjeta_clave='eliminacion' then
    update public.papa_caliente_jugadores
    set exclusion_hasta_ronda=s.ronda
    where sala_id=p_sala and cedula=p_objetivo and estado='activo';
    v_effect:=jsonb_build_object('resultado','excluido_hasta_siguiente_ronda','objetivo',p_objetivo,'animacion','eliminacion');

  elsif v_card.tarjeta_clave='pasar_turno' then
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
    p_sala,p_ced,v_card.tarjeta_clave,s.ronda,'tarjeta_activada',
    jsonb_strip_nulls(v_effect||jsonb_build_object('objetivo',p_objetivo))
  );

  return jsonb_build_object(
    'activada',true,'tarjeta',v_card.tarjeta_clave,'resultado',v_effect,
    'turno_actualizado',v_card.tarjeta_clave='pasar_turno'
  );
end;
$function$;

comment on function public.papa_caliente_tarjeta_activar(text,text,uuid,uuid,text) is
'Activa tarjetas de participantes activos durante una partida, independientemente de quien tenga la papa; valida una activación por jugador y ronda.';
