-- Daily reward cap for the puzzle game: max 100 points per user per Bogota calendar day.
DO $migration$
DECLARE
  v_def text;
  v_old text;
  v_new text;
BEGIN
  v_def := pg_get_functiondef('public.rompecabezas_finalizar(text,text,uuid,integer[])'::regprocedure);
  v_old := 'v_elapsed integer; v_total integer;';
  v_new := 'v_elapsed integer; v_total integer; v_daily integer:=0; v_remaining integer:=0;';
  IF position(v_old in v_def)=0 THEN RAISE EXCEPTION 'Expected declaration not found'; END IF;
  v_def := replace(v_def,v_old,v_new);
  v_old := '  v_reward:=v_attempt.puntos_configurados;';
  v_new := $replace$
  select coalesce(sum(c.puntos),0)::integer into v_daily
  from public.rompecabezas_completados c
  where c.cedula=p_ced
    and (c.completado_en at time zone 'America/Bogota')::date=(now() at time zone 'America/Bogota')::date;
  v_remaining:=greatest(0,100-v_daily);
  v_reward:=least(v_attempt.puntos_configurados,v_remaining);
$replace$;
  IF position(v_old in v_def)=0 THEN RAISE EXCEPTION 'Expected reward assignment not found'; END IF;
  v_def := replace(v_def,v_old,v_new);
  v_old := '''points_total'',v_total,''elapsed_seconds'',v_elapsed';
  v_new := '''points_total'',v_total,''points_today'',v_daily+v_reward,''daily_points_remaining'',greatest(0,100-v_daily-v_reward),''elapsed_seconds'',v_elapsed';
  IF position(v_old in v_def)=0 THEN RAISE EXCEPTION 'Expected finalizer response not found'; END IF;
  v_def := replace(v_def,v_old,v_new);
  EXECUTE v_def;

  v_def := pg_get_functiondef('public.rompecabezas_usuario_estado(text,text)'::regprocedure);
  v_old := '''points_total'',(select coalesce(sum(puntos),0) from public.sala_juegos_recompensas where cedula=p_ced)';
  v_new := '''points_total'',(select coalesce(sum(puntos),0) from public.sala_juegos_recompensas where cedula=p_ced),
  ''points_today'',(select coalesce(sum(c.puntos),0) from public.rompecabezas_completados c where c.cedula=p_ced and (c.completado_en at time zone ''America/Bogota'')::date=(now() at time zone ''America/Bogota'')::date),
  ''daily_points_remaining'',greatest(0,100-(select coalesce(sum(c.puntos),0) from public.rompecabezas_completados c where c.cedula=p_ced and (c.completado_en at time zone ''America/Bogota'')::date=(now() at time zone ''America/Bogota'')::date))';
  IF position(v_old in v_def)=0 THEN RAISE EXCEPTION 'Expected user-state response not found'; END IF;
  v_def := replace(v_def,v_old,v_new);
  EXECUTE v_def;
END;
$migration$;
-- Keep the RPC response accurate even when the level was already completed.
DO $response$
DECLARE
  v_def text;
  v_old text := ' select coalesce(sum(puntos),0) into v_total from public.sala_juegos_recompensas where cedula=p_ced;';
  v_new text := $replacement$
 select coalesce(sum(puntos),0) into v_total from public.sala_juegos_recompensas where cedula=p_ced;
 select coalesce(sum(c.puntos),0)::integer into v_daily
 from public.rompecabezas_completados c
 where c.cedula=p_ced
   and (c.completado_en at time zone 'America/Bogota')::date=(now() at time zone 'America/Bogota')::date;
$replacement$;
BEGIN
 v_def:=pg_get_functiondef('public.rompecabezas_finalizar(text,text,uuid,integer[])'::regprocedure);
 IF position(v_old in v_def)>0 THEN
   v_def:=replace(v_def,v_old,v_new);
   v_def:=replace(v_def,'''points_today'',v_daily+v_reward,''daily_points_remaining'',greatest(0,100-v_daily-v_reward)',
                         '''points_today'',v_daily,''daily_points_remaining'',greatest(0,100-v_daily)');
   EXECUTE v_def;
 END IF;
END;
$response$;
