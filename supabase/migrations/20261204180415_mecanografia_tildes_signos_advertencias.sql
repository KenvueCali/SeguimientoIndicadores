-- En mecanografía, los errores de tildes y signos son advertencias:
-- permiten completar la sesión y descuentan un punto del premio por velocidad.
-- Los errores en letras/palabras siguen registrándose sin puntos.
create or replace function public.mecanografia_finalizar_sesion(p_ced text,p_clave text,p_sesion uuid,p_texto text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare
 v_session public.mecanografia_sesiones%rowtype;
 v_config public.mecanografia_config%rowtype;
 v_elapsed numeric;
 v_ppm numeric;
 v_speed text;
 v_points integer;
 v_count integer;
 v_month text;
 v_today date;
 v_input text;
 v_target text;
 v_input_content text;
 v_target_content text;
 v_correct boolean;
 v_style_error boolean;
begin
 perform public._user(p_ced,p_clave);
 if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then
   raise exception 'El perfil creador no participa en este reto';
 end if;
 perform pg_advisory_xact_lock(hashtext('mecanografia:'||p_ced));
 select * into v_session
 from public.mecanografia_sesiones
 where id=p_sesion and cedula=p_ced and finalizada_en is null
 for update;
 if v_session.id is null then raise exception 'La sesión no existe o ya fue cerrada'; end if;
 if length(trim(coalesce(p_texto,'')))=0 then raise exception 'Escribe al menos un carácter antes de enviar'; end if;

 -- Primero se conserva la comparación estricta para detectar advertencias.
 v_input:=regexp_replace(lower(trim(coalesce(p_texto,''))),'\\s+',' ','g');
 v_target:=regexp_replace(lower(trim(v_session.frase)),'\\s+',' ','g');
 v_style_error:=v_input<>v_target;

 -- Se normalizan tildes vocálicas y signos para validar el contenido de las palabras.
 v_input_content:=regexp_replace(translate(v_input,'áéíóúü','aeiouu'),'[[:punct:]]','','g');
 v_target_content:=regexp_replace(translate(v_target,'áéíóúü','aeiouu'),'[[:punct:]]','','g');
 v_input_content:=regexp_replace(v_input_content,'\\s+',' ','g');
 v_target_content:=regexp_replace(v_target_content,'\\s+',' ','g');
 v_correct:=v_input_content=v_target_content;

 v_elapsed:=extract(epoch from(clock_timestamp()-v_session.iniciada_en));
 if v_elapsed<1 then raise exception 'La sesión terminó demasiado rápido'; end if;
 select * into v_config from public.mecanografia_config where id=true;
 v_today:=(now() at time zone 'America/Bogota')::date;
 update public.mecanografia_sesiones set fecha_local=v_today where id=p_sesion;
 select count(*) into v_count
 from public.mecanografia_sesiones
 where cedula=p_ced and fecha_local=v_today and finalizada_en is not null;
 if v_count>=30 then raise exception 'Alcanzaste el límite diario de sesiones'; end if;

 v_ppm:=round((v_session.palabras*60.0)/v_elapsed,2);
 if v_ppm>=v_config.ppm_rapida then v_speed:='rapida';v_points:=v_config.puntos_rapida;
 elsif v_ppm>=v_config.ppm_media then v_speed:='media';v_points:=v_config.puntos_media;
 else v_speed:='lenta';v_points:=v_config.puntos_lenta; end if;

 -- Las diferencias solo de tildes o puntuación no bloquean la sesión.
 -- Se descuenta un único punto por oración con una o más de estas diferencias.
 if not v_correct then
   v_points:=0;
 elsif v_style_error then
   v_points:=greatest(0,v_points-1);
 end if;

 update public.mecanografia_sesiones
 set finalizada_en=clock_timestamp(),ppm=v_ppm,velocidad=v_speed,puntos=v_points
 where id=p_sesion;

 v_month:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
 insert into public.mecanografia_recompensas(sesion_id,cedula,mes,puntos)
 values(p_sesion,p_ced,v_month,v_points);

 select count(*) into v_count
 from public.mecanografia_sesiones
 where cedula=p_ced and fecha_local=v_today and finalizada_en is not null;

 return jsonb_build_object(
   'correct',v_correct,
   'style_error',v_style_error and v_correct,
   'ppm',v_ppm,
   'speed',v_speed,
   'points_earned',v_points,
   'sessions_today',v_count,
   'sessions_remaining',greatest(0,30-v_count),
   'words',v_session.palabras
 );
end $$;

notify pgrst,'reload schema';
