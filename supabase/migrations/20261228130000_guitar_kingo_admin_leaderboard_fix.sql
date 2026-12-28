-- Fix admin leaderboard JSON aggregation parentheses.
create or replace function public.guitar_kingo_admin_estado_v2(p_admin text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
begin
 perform public._admin(p_admin);
 return jsonb_build_object('songs',coalesce((
  select jsonb_agg(jsonb_build_object(
   'id',c.id,'title',c.titulo,'youtube_id',c.youtube_id,'bpm',c.bpm,'difficulty',c.dificultad,'notes',c.notas,
   'points',c.puntos_por_partida,'starts_at',c.inicia_en,'ends_at',c.termina_en,'status',c.estado,'groups',c.grupos,'power_config',c.power_config,
   'leaderboard',coalesce((
    select jsonb_agg(jsonb_build_object('name',u.nombre,'score',s.puntaje,'difficulty',s.dificultad_jugada,'accuracy',s.precision,'best_combo',s.mejor_combo)
     order by s.puntaje desc,s.precision desc,s.mejor_combo desc)
    from public.guitar_kingo_sesiones s
    join public.usuarios u on u.cedula=s.cedula
    where s.cancion_id=c.id and s.finalizada_en is not null
     and s.id=(select s2.id from public.guitar_kingo_sesiones s2
       where s2.cancion_id=c.id and s2.cedula=s.cedula and s2.dificultad_jugada=s.dificultad_jugada
       and s2.finalizada_en is not null order by s2.puntaje desc,s2.finalizada_en asc limit 1)
   ),'[]'::jsonb)
  ) order by c.creada_en desc)
  from public.guitar_kingo_canciones c
 ),'[]'::jsonb));
end $$;
