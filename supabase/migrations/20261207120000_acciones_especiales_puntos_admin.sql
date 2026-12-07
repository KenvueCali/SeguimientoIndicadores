-- Agrega la categoría de puntos extraordinarios "Acciones especiales".
-- La función mantiene la validación administrativa mediante public._admin(p_admin).
alter table public.ajustes_puntos_admin
  drop constraint if exists ajustes_puntos_admin_categoria_check;

alter table public.ajustes_puntos_admin
  add constraint ajustes_puntos_admin_categoria_check
  check (categoria in ('indicadores','misiones','atenciones_increibles','sala_juegos','acciones_especiales'));

create or replace function public.admin_asignar_puntos_usuario(
  p_admin text, p_ced text, p_categoria text, p_puntos integer, p_motivo text
) returns jsonb
language plpgsql security definer set search_path to public, extensions
as $function$
declare
  v_nombre text;
  v_mes text := to_char(now() at time zone 'America/Bogota','YYYY-MM');
  v_id bigint;
begin
  -- Solo una sesión administrativa válida puede entregar puntos.
  perform public._admin(p_admin);

  if p_ced is null or btrim(p_ced) = '' then
    raise exception 'Selecciona un usuario';
  end if;
  if p_categoria not in ('indicadores','misiones','atenciones_increibles','sala_juegos','acciones_especiales') then
    raise exception 'Categoría de puntos no válida';
  end if;
  if p_puntos is null or p_puntos < 1 or p_puntos > 1000000 then
    raise exception 'La cantidad debe estar entre 1 y 1.000.000 puntos';
  end if;
  if p_motivo is null or length(btrim(p_motivo)) < 3 or length(btrim(p_motivo)) > 300 then
    raise exception 'Indica un motivo de 3 a 300 caracteres';
  end if;

  select nombre into v_nombre
  from public.usuarios
  where cedula=btrim(p_ced) and coalesce(rol,'agente') <> 'creador';

  if v_nombre is null then
    raise exception 'El usuario no existe o no participa en el ranking';
  end if;

  insert into public.ajustes_puntos_admin(cedula,categoria,puntos,motivo,mes,creado_por)
  values(btrim(p_ced),p_categoria,p_puntos,btrim(p_motivo),v_mes,'Administrador')
  returning id into v_id;

  return jsonb_build_object(
    'id',v_id,'cedula',btrim(p_ced),'nombre',v_nombre,
    'categoria',p_categoria,'puntos',p_puntos,'mes',v_mes
  );
end;
$function$;

revoke all on function public.admin_asignar_puntos_usuario(text,text,text,integer,text) from public;
grant execute on function public.admin_asignar_puntos_usuario(text,text,text,integer,text) to anon, authenticated;

notify pgrst,'reload schema';
