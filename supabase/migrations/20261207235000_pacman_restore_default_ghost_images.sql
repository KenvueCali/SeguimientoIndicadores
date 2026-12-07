-- Permite que el administrador restaure cada enemigo de Pac-Man a su dibujo clásico.
-- Eliminar el registro hace que el cliente vuelva a usar el personaje vectorial integrado.
create or replace function public.pacman_admin_imagen_restaurar(p_admin text,p_enemigo integer)
returns void
language plpgsql
security definer
set search_path to public,extensions
as $function$
begin
  perform public._admin(p_admin);
  if p_enemigo is null or p_enemigo < 1 or p_enemigo > 4 then
    raise exception 'Selecciona uno de los cuatro enemigos';
  end if;
  delete from public.pacman_personajes where enemigo = p_enemigo;
end;
$function$;

revoke all on function public.pacman_admin_imagen_restaurar(text,integer) from public;
grant execute on function public.pacman_admin_imagen_restaurar(text,integer) to anon,authenticated;
notify pgrst,'reload schema';
