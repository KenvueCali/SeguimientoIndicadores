-- Mecanografía now reports the active month's earned points, not a lifetime sum.
create or replace function public.mecanografia_usuario_estado(p_ced text,p_clave text)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare
  v_count integer;
  v_config public.mecanografia_config%rowtype;
  v_points integer;
  v_month text:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
begin
  perform public._user(p_ced,p_clave);
  if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then
    raise exception 'El perfil creador no participa en este reto';
  end if;
  select * into v_config from public.mecanografia_config where id=true;
  select count(*) into v_count
  from public.mecanografia_sesiones
  where cedula=p_ced
    and fecha_local=(now() at time zone 'America/Bogota')::date
    and finalizada_en is not null;
  select coalesce(sum(puntos),0) into v_points
  from public.mecanografia_recompensas
  where cedula=p_ced and mes=v_month;
  return jsonb_build_object(
    'sessions_today',v_count,
    'sessions_limit',v_config.sesiones_diarias,
    'sessions_remaining',greatest(0,v_config.sesiones_diarias-v_count),
    'points_total',v_points,
    'points_month',v_points,
    'fast_ppm',v_config.ppm_rapida,
    'medium_ppm',v_config.ppm_media,
    'fast_points',v_config.puntos_rapida,
    'medium_points',v_config.puntos_media,
    'slow_points',v_config.puntos_lenta,
    'active',(select count(*)>0 from public.mecanografia_frases where activa)
  );
end;
$function$;
