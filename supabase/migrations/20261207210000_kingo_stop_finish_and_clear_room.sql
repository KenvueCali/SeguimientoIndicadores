-- Permite que cualquier participante de una sesión finalizada la cierre y elimine sus datos operativos.
-- Las recompensas y partidas acreditadas se guardan en tablas independientes y no se modifican.
create or replace function public.stop_finalizar_limpiar_sala(
  p_ced text,
  p_clave text,
  p_sala uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $function$
declare
  s public.stop_salas%rowtype;
begin
  perform public._user(p_ced, p_clave);

  select *
    into s
    from public.stop_salas
   where id = p_sala
   for update;

  -- Idempotente: si otro participante ya limpió la sala, no se considera un error.
  if not found then
    return jsonb_build_object('cleaned', true, 'already_cleaned', true);
  end if;

  if s.estado <> 'finalizada' then
    raise exception 'Solo puedes limpiar una sesión que haya finalizado';
  end if;

  if not exists (
    select 1
      from public.stop_jugadores
     where sala_id = p_sala
       and cedula = p_ced
       and unido = true
  ) then
    raise exception 'No perteneces a esta sesión';
  end if;

  -- Las tablas stop_jugadores, stop_respuestas y stop_votos se eliminan por cascada.
  -- sala_juegos_partidas y sala_juegos_recompensas no dependen de stop_salas.
  delete from public.stop_salas where id = p_sala;

  return jsonb_build_object('cleaned', true, 'already_cleaned', false);
end;
$function$;

revoke all on function public.stop_finalizar_limpiar_sala(text, text, uuid) from public;
grant execute on function public.stop_finalizar_limpiar_sala(text, text, uuid) to anon, authenticated;
