-- Evita mostrar aves cuyo nivel fue desactivado por el administrador.
create or replace function public.sala_juegos_usuario(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path to public,extensions as $function$
declare v_user public.usuarios%rowtype; v_record public.sala_juegos_records%rowtype; v_points integer;
 v_month text := to_char(now() at time zone 'America/Bogota','YYYY-MM');
begin
 perform public._user(p_ced,p_clave);
 select * into v_user from public.usuarios where cedula=p_ced;
 if v_user.rol='creador' then raise exception 'El perfil creador no participa en la Sala de juegos'; end if;
 select coalesce(valor_int,2) into v_points from public.configuracion_ranking where clave='puntos_nuevo_record_flappy';
 select * into v_record from public.sala_juegos_records where cedula=p_ced;
 return jsonb_build_object(
  'points_per_record',coalesce(v_points,2),
  'record',coalesce(v_record.mejor_puntaje,0),
  'last_score',coalesce(v_record.ultimo_puntaje,0),
  'sessions',coalesce(v_record.partidas,0),
  'points_total',coalesce(v_record.puntos_acumulados,0),
  'points_month',(select coalesce(sum(puntos),0) from public.sala_juegos_recompensas where cedula=p_ced and mes=v_month),
  'levels',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',nombre,'score',puntaje_requerido,'unlocked',coalesce(v_record.mejor_puntaje,0)>=puntaje_requerido) order by puntaje_requerido) from public.sala_juegos_niveles where activa),'[]'::jsonb),
  'birds',coalesce((select jsonb_agg(jsonb_build_object('id',b.id,'name',b.nombre,'image',b.imagen_data,'unlock_score',b.puntaje_desbloqueo) order by b.puntaje_desbloqueo,b.creada_en,b.id)
    from public.sala_juegos_aves b join public.sala_juegos_niveles n on n.puntaje_requerido=b.puntaje_desbloqueo and n.activa
    where b.activa and b.puntaje_desbloqueo<=coalesce(v_record.mejor_puntaje,0)),'[]'::jsonb)
 );
end;$function$;
revoke all on function public.sala_juegos_usuario(text,text) from public;
grant execute on function public.sala_juegos_usuario(text,text) to anon,authenticated;
notify pgrst,'reload schema';
