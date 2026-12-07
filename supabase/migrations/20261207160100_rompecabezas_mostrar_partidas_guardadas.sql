create or replace function public.rompecabezas_usuario_estado(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
begin
 perform public._user(p_ced,p_clave);
 if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en la Sala de juegos'; end if;
 return jsonb_build_object(
  'levels',coalesce((select jsonb_agg(jsonb_build_object(
   'id',n.id,'name',n.nombre,'order',n.orden,'pieces',n.piezas,'points',n.puntos,
   'images_count',(select count(*) from public.rompecabezas_imagenes i where i.nivel_id=n.id and i.activa),
   'completed',exists(select 1 from public.rompecabezas_completados c where c.cedula=p_ced and c.nivel_id=n.id),
   'completed_at',(select c.completado_en from public.rompecabezas_completados c where c.cedula=p_ced and c.nivel_id=n.id),
   'has_progress',exists(select 1 from public.rompecabezas_intentos a where a.cedula=p_ced and a.nivel_id=n.id and a.finalizada_en is null and a.iniciada_en>now()-interval '4 hours'),
   'progress_saved_at',(select max(a.guardado_en) from public.rompecabezas_intentos a where a.cedula=p_ced and a.nivel_id=n.id and a.finalizada_en is null and a.iniciada_en>now()-interval '4 hours')
  ) order by n.orden,n.creado_en) from public.rompecabezas_niveles n where n.activa),'[]'::jsonb),
  'completed_count',(select count(*) from public.rompecabezas_completados where cedula=p_ced),
  'points_total',(select coalesce(sum(puntos),0) from public.sala_juegos_recompensas where cedula=p_ced)
 );
end; $$;
revoke all on function public.rompecabezas_usuario_estado(text,text) from public;
grant execute on function public.rompecabezas_usuario_estado(text,text) to anon,authenticated;
