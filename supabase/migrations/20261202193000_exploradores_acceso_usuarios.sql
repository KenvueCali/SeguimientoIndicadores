-- Permitir el acceso al juego a todas las cuentas de usuario de la aplicación.
-- El perfil de creador también puede participar; la administración sigue usando _admin.
create or replace function public._explorador_usuario_cedula(p_ced text,p_clave text)
returns text language plpgsql security definer set search_path=public,extensions as $$
declare v_rol text;
begin
  perform public._user(p_ced,p_clave);
  select rol into v_rol from public.usuarios where cedula=p_ced;
  if v_rol not in ('agente','creador') then raise exception 'Esta cuenta no tiene acceso al juego'; end if;
  return p_ced;
end $$;
revoke all on function public._explorador_usuario_cedula(text,text) from public,anon,authenticated;
