-- Papa Caliente: si el destinatario dejó de estar activo entre la carga y el pase,
-- seleccionar automáticamente a otro jugador activo. Los relojes siguen independientes.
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

  -- El reloj global siempre tiene prioridad: al vencer, termina la ronda.
  if clock_timestamp()>=s.turno_vence_en then
    return public.papa_caliente__avanzar(p_sala);
  end if;

  -- El reloj individual solo elimina al jugador que conserva la papa.
  if clock_timestamp()>=t.vence_en then
    update public.papa_caliente_turnos
    set estado='expirado'
    where id=t.id and estado in ('activo','respondido');

    update public.papa_caliente_jugadores
    set estado='eliminado',eliminado_en=clock_timestamp()
    where sala_id=p_sala and cedula=p_ced and estado='activo';

    return public.papa_caliente__avanzar(p_sala);
  end if;

  if t.estado<>'respondido' then
    raise exception 'Primero debes enviar una palabra válida';
  end if;

  -- Si el destinatario seleccionado dejó de estar activo por una actualización
  -- concurrente, el servidor elige otro activo en vez de bloquear la partida.
  if p_destino is not null and (
    p_destino=p_ced
    or not exists(
      select 1
      from public.papa_caliente_jugadores
      where sala_id=p_sala and cedula=p_destino and estado='activo'
    )
  ) then
    p_destino:=null;
  end if;

  if p_destino is null and not exists(
    select 1
    from public.papa_caliente_jugadores
    where sala_id=p_sala and estado='activo' and cedula<>p_ced
  ) then
    return public.papa_caliente__avanzar(p_sala);
  end if;

  return public.papa_caliente__avanzar(p_sala,p_destino);
end;
$$;
