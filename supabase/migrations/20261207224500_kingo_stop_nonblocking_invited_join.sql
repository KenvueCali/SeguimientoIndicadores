-- STOP: evita bloqueos de clave foránea al unirse varios invitados a la vez.
create or replace function public.stop_unirse_sala(
  p_ced text,
  p_clave text,
  p_sala uuid
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $function$
declare
  s public.stop_salas%rowtype;
  n integer;
  ya_unido boolean;
begin
  perform public._user(p_ced, p_clave);

  -- NO KEY UPDATE protege el control de cupos y serializa ingresos,
  -- pero permite los KEY SHARE internos de las claves foráneas.
  select *
    into s
    from public.stop_salas
   where id = p_sala
   for no key update;

  if not found then
    raise exception 'La sala ya no está disponible';
  end if;

  select j.unido
    into ya_unido
    from public.stop_jugadores j
   where j.sala_id = p_sala
     and j.cedula = p_ced;

  if found and ya_unido then
    if s.estado = 'finalizada' then
      raise exception 'La partida ya finalizó';
    end if;
    return;
  end if;

  if s.estado <> 'lobby' then
    raise exception 'La partida ya comenzó y esta cuenta no figura como participante';
  end if;

  select count(*) into n
    from public.stop_jugadores
   where sala_id = p_sala
     and unido = true;

  if n >= s.max_jugadores then
    raise exception 'La sala alcanzó su máximo de participantes';
  end if;

  update public.stop_jugadores
     set unido = true,
         unido_en = coalesce(unido_en, now())
   where sala_id = p_sala
     and cedula = p_ced;

  if not found then
    raise exception 'No tienes invitación para esta sala';
  end if;
end;
$function$;

revoke all on function public.stop_unirse_sala(text, text, uuid) from public;
grant execute on function public.stop_unirse_sala(text, text, uuid) to anon, authenticated;
