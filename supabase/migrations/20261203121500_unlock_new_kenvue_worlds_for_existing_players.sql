-- Unlock newly created sequential worlds for users who already completed every prior world.
create or replace function public.sala_juegos_mundos_usuario(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path to public,extensions as $function$
begin
 perform public._user(p_ced,p_clave);
 insert into public.sala_juegos_progreso_mundos(cedula,mundo_id)
 select p_ced,m.id from public.sala_juegos_mundos m
 where m.activa and not exists (
  select 1 from public.sala_juegos_mundos prev
  where prev.activa and prev.orden<m.orden
   and not exists(select 1 from public.sala_juegos_progreso_mundos p where p.cedula=p_ced and p.mundo_id=prev.id and p.completado_en is not null)
 ) on conflict(cedula,mundo_id) do nothing;
 return coalesce((select jsonb_agg(jsonb_build_object(
  'id',m.id,'name',m.nombre,'brand',m.marca,'description',m.descripcion,'order',m.orden,'cover',m.portada_data,'background',m.fondo_data,
  'unlocked',wp.mundo_id is not null,'completed',wp.completado_en is not null,
  'levels',coalesce((select jsonb_agg(jsonb_build_object(
   'id',e.id,'name',e.nombre,'order',e.orden,'target',e.puntaje_objetivo,'difficulty',e.dificultad,'speed',e.velocidad,'gap',e.espacio_obstaculos,
   'completed',p.nivel_id is not null,
   'unlocked',(wp.mundo_id is not null and (wp.completado_en is not null or not exists(
    select 1 from public.sala_juegos_etapas prev where prev.mundo_id=m.id and prev.activa and prev.orden<e.orden
     and not exists(select 1 from public.sala_juegos_progreso_niveles pp where pp.cedula=p_ced and pp.nivel_id=prev.id)
   )))
  ) order by e.orden) from public.sala_juegos_etapas e left join public.sala_juegos_progreso_niveles p on p.cedula=p_ced and p.nivel_id=e.id where e.mundo_id=m.id and e.activa),'[]'::jsonb)
 ) order by m.orden) from public.sala_juegos_mundos m left join public.sala_juegos_progreso_mundos wp on wp.cedula=p_ced and wp.mundo_id=m.id where m.activa),'[]'::jsonb);
end;$function$;
revoke all on function public.sala_juegos_mundos_usuario(text,text) from public;
grant execute on function public.sala_juegos_mundos_usuario(text,text) to anon,authenticated;
notify pgrst,'reload schema';