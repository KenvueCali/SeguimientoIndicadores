-- Papa Caliente: exponer al participante actual sus intentos privados para habilitar el pase aleatorio.
-- La cifra no se incluye en el estado público de la sala: cada jugador consulta únicamente su propio turno.

begin;

create or replace function public.papa_caliente_mi_turno_estado(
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
  v_attempts integer:=0;
  v_is_current boolean:=false;
  v_can_pass boolean:=false;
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
      v_attempts:=least(2,greatest(0,coalesce(t.intentos_incorrectos,0)));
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
    'puede_pasarpapa_aleatorio',v_can_pass
  );
end;
$$;

revoke all on function public.papa_caliente_mi_turno_estado(text,text,uuid)
  from public,anon,authenticated;
grant execute on function public.papa_caliente_mi_turno_estado(text,text,uuid)
  to anon,authenticated;

commit;
