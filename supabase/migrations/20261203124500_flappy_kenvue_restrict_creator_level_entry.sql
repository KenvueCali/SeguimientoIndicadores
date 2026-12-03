create or replace function public.sala_juegos_iniciar_nivel(p_ced text,p_clave text,p_nivel_id uuid)
returns uuid language plpgsql security definer set search_path to public,extensions as $function$
declare v_world uuid; v_order integer; v_id uuid;
begin
 perform public._user(p_ced,p_clave);
 if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then
  raise exception 'El perfil creador no participa en la Sala de juegos';
 end if;
 select e.mundo_id,e.orden into v_world,v_order
 from public.sala_juegos_etapas e join public.sala_juegos_mundos m on m.id=e.mundo_id
 where e.id=p_nivel_id and e.activa and m.activa;
 if v_world is null then raise exception 'Este nivel no está disponible'; end if;
 if not exists(select 1 from public.sala_juegos_progreso_mundos where cedula=p_ced and mundo_id=v_world) then raise exception 'Primero debes desbloquear este mundo'; end if;
 if exists(select 1 from public.sala_juegos_etapas prev where prev.mundo_id=v_world and prev.activa and prev.orden<v_order and not exists(select 1 from public.sala_juegos_progreso_niveles p where p.cedula=p_ced and p.nivel_id=prev.id))
  and not exists(select 1 from public.sala_juegos_progreso_mundos where cedula=p_ced and mundo_id=v_world and completado_en is not null) then
  raise exception 'Completa el nivel anterior para continuar';
 end if;
 insert into public.sala_juegos_partidas(cedula,nivel_id) values(p_ced,p_nivel_id) returning id into v_id;
 return v_id;
end;$function$;
revoke all on function public.sala_juegos_iniciar_nivel(text,text,uuid) from public;
grant execute on function public.sala_juegos_iniciar_nivel(text,text,uuid) to anon,authenticated;
notify pgrst,'reload schema';