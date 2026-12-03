create or replace function public.sala_juegos_mundos_admin_estado(p_admin text)
returns jsonb language plpgsql security definer set search_path to public,extensions as $function$
begin
 perform public._admin(p_admin);
 return coalesce((select jsonb_agg(jsonb_build_object(
  'id',m.id,'name',m.nombre,'brand',m.marca,'description',m.descripcion,'order',m.orden,'cover',m.portada_data,'background',m.fondo_data,'active',m.activa,
  'unlocked_users',(select count(*) from public.sala_juegos_progreso_mundos p where p.mundo_id=m.id),
  'completed_users',(select count(*) from public.sala_juegos_progreso_mundos p where p.mundo_id=m.id and p.completado_en is not null),
  'levels',coalesce((select jsonb_agg(jsonb_build_object(
   'id',e.id,'name',e.nombre,'order',e.orden,'target',e.puntaje_objetivo,'difficulty',e.dificultad,'speed',e.velocidad,'gap',e.espacio_obstaculos,'active',e.activa,
   'completed_users',(select count(*) from public.sala_juegos_progreso_niveles p where p.nivel_id=e.id)
  ) order by e.orden) from public.sala_juegos_etapas e where e.mundo_id=m.id),'[]'::jsonb)
 ) order by m.orden) from public.sala_juegos_mundos m),'[]'::jsonb);
end;$function$;
revoke all on function public.sala_juegos_mundos_admin_estado(text) from public;
grant execute on function public.sala_juegos_mundos_admin_estado(text) to anon,authenticated;
notify pgrst,'reload schema';