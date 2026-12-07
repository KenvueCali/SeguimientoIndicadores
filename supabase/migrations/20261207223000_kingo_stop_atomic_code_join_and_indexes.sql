-- STOP: ingreso por código atómico y consultas de sala más ligeras.
-- El jugador queda unido en la misma transacción que valida el código.
create index if not exists stop_jugadores_sala_unido_orden_idx
  on public.stop_jugadores (sala_id, unido, unido_en, cedula);

create or replace function public.stop_buscar_codigo(
  p_ced text,
  p_clave text,
  p_codigo text
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $function$
declare
  s public.stop_salas%rowtype;
  nm text;
  n integer;
  membership_exists boolean := false;
  already_joined boolean := false;
begin
  perform public._user(p_ced, p_clave);

  if nullif(upper(btrim(coalesce(p_codigo, ''))), '') is null then
    raise exception 'Escribe el código de la sala';
  end if;

  -- NO KEY UPDATE serializa los ingresos concurrentes sin bloquear las
  -- comprobaciones FK KEY SHARE que realizan las tablas hijas.
  select *
    into s
    from public.stop_salas
   where codigo = upper(btrim(p_codigo))
     and estado <> 'finalizada'
   for no key update;

  if not found then
    raise exception 'No encontramos una sala disponible con ese código';
  end if;

  select j.unido
    into already_joined
    from public.stop_jugadores j
   where j.sala_id = s.id
     and j.cedula = p_ced;
  membership_exists := found;

  -- Una sala que ya inició no admite nuevos participantes, pero permite
  -- recuperar la conexión de alguien que ya estaba unido.
  if s.estado <> 'lobby' then
    if not membership_exists or not already_joined then
      raise exception 'La partida ya comenzó. El creador debe invitarte antes de iniciarla';
    end if;
    return jsonb_build_object('id', s.id, 'estado', s.estado, 'joined', true);
  end if;

  select count(*) into n
    from public.stop_jugadores
   where sala_id = s.id
     and unido = true;

  if not membership_exists or not already_joined then
    if n >= s.max_jugadores then
      raise exception 'La sala alcanzó su máximo de participantes';
    end if;

    select u.nombre
      into nm
      from public.usuarios u
     where u.cedula = p_ced;

    if membership_exists then
      update public.stop_jugadores
         set unido = true,
             unido_en = coalesce(unido_en, now())
       where sala_id = s.id
         and cedula = p_ced;
    else
      insert into public.stop_jugadores(
        sala_id, cedula, nombre, invitado_por, unido, unido_en
      )
      values (
        s.id, p_ced, coalesce(nm, p_ced), s.creador_cedula, true, now()
      );
    end if;
  end if;

  return jsonb_build_object('id', s.id, 'estado', s.estado, 'joined', true);
end;
$function$;

revoke all on function public.stop_buscar_codigo(text, text, text) from public;
grant execute on function public.stop_buscar_codigo(text, text, text) to anon, authenticated;
