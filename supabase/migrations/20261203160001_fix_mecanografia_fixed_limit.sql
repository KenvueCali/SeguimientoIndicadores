-- Refuerza el límite fijo de 30 sesiones y libera sesiones abandonadas tras 15 minutos.
drop function if exists public.mecanografia_admin_config_guardar(text,integer,integer,integer,integer,integer,integer);
create or replace function public.mecanografia_admin_config_guardar(p_admin text,p_ppm_rapida integer,p_ppm_media integer,p_puntos_rapida integer,p_puntos_media integer,p_puntos_lenta integer)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
begin
 perform public._admin(p_admin);
 if p_ppm_media<1 or p_ppm_rapida<=p_ppm_media then raise exception 'La velocidad rápida debe ser mayor que la velocidad media';end if;
 if least(p_puntos_rapida,p_puntos_media,p_puntos_lenta)<0 or greatest(p_puntos_rapida,p_puntos_media,p_puntos_lenta)>1000 then raise exception 'Los puntos deben estar entre 0 y 1000';end if;
 update public.mecanografia_config set ppm_rapida=p_ppm_rapida,ppm_media=p_ppm_media,puntos_rapida=p_puntos_rapida,puntos_media=p_puntos_media,puntos_lenta=p_puntos_lenta,actualizado_en=now() where id=true;
 return (select to_jsonb(c) from public.mecanografia_config c where id=true);
end $$;
create or replace function public.mecanografia_iniciar_sesion(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_count integer;v_phrase public.mecanografia_frases%rowtype;v_session uuid;v_words integer;v_existing uuid;
begin
 perform public._user(p_ced,p_clave);
 if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en este reto';end if;
 perform pg_advisory_xact_lock(hashtext('mecanografia:'||p_ced));
 delete from public.mecanografia_sesiones where cedula=p_ced and finalizada_en is null and iniciada_en<now()-interval '15 minutes';
 select count(*) into v_count from public.mecanografia_sesiones where cedula=p_ced and fecha_local=(now() at time zone 'America/Bogota')::date and finalizada_en is not null;
 if v_count>=30 then raise exception 'Ya completaste las 30 sesiones permitidas para hoy';end if;
 select id into v_existing from public.mecanografia_sesiones where cedula=p_ced and finalizada_en is null order by iniciada_en desc limit 1;
 if v_existing is not null then raise exception 'Ya tienes una sesión en curso. Complétala antes de iniciar otra';end if;
 select * into v_phrase from public.mecanografia_frases where activa order by random() limit 1;
 if v_phrase.id is null then raise exception 'No hay oraciones activas disponibles. Vuelve más tarde';end if;
 v_words:=array_length(regexp_split_to_array(trim(v_phrase.frase),'\s+'),1);
 insert into public.mecanografia_sesiones(cedula,frase_id,frase,palabras) values(p_ced,v_phrase.id,v_phrase.frase,v_words) returning id into v_session;
 return jsonb_build_object('session_id',v_session,'phrase',v_phrase.frase,'words',v_words,'started_at',now(),'sessions_today',v_count,'sessions_remaining',30-v_count);
end $$;
create or replace function public.mecanografia_finalizar_sesion(p_ced text,p_clave text,p_sesion uuid,p_texto text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_session public.mecanografia_sesiones%rowtype;v_config public.mecanografia_config%rowtype;v_elapsed numeric;v_ppm numeric;v_speed text;v_points integer;v_count integer;v_month text;v_today date;
begin
 perform public._user(p_ced,p_clave);
 if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en este reto';end if;
 perform pg_advisory_xact_lock(hashtext('mecanografia:'||p_ced));
 select * into v_session from public.mecanografia_sesiones where id=p_sesion and cedula=p_ced and finalizada_en is null for update;
 if v_session.id is null then raise exception 'La sesión no existe o ya fue cerrada';end if;
 if regexp_replace(lower(trim(coalesce(p_texto,''))),'\s+',' ','g')<>regexp_replace(lower(trim(v_session.frase)),'\s+',' ','g') then raise exception 'El texto no coincide con la oración';end if;
 v_elapsed:=extract(epoch from(clock_timestamp()-v_session.iniciada_en));
 if v_elapsed<1 then raise exception 'La sesión terminó demasiado rápido';end if;
 select * into v_config from public.mecanografia_config where id=true;
 v_today:=(now() at time zone 'America/Bogota')::date;
 update public.mecanografia_sesiones set fecha_local=v_today where id=p_sesion;
 select count(*) into v_count from public.mecanografia_sesiones where cedula=p_ced and fecha_local=v_today and finalizada_en is not null;
 if v_count>=30 then raise exception 'Alcanzaste el límite diario de sesiones';end if;
 v_ppm:=round((v_session.palabras*60.0)/v_elapsed,2);
 if v_ppm>=v_config.ppm_rapida then v_speed:='rapida';v_points:=v_config.puntos_rapida;
 elsif v_ppm>=v_config.ppm_media then v_speed:='media';v_points:=v_config.puntos_media;
 else v_speed:='lenta';v_points:=v_config.puntos_lenta;end if;
 update public.mecanografia_sesiones set finalizada_en=clock_timestamp(),ppm=v_ppm,velocidad=v_speed,puntos=v_points where id=p_sesion;
 v_month:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
 insert into public.mecanografia_recompensas(sesion_id,cedula,mes,puntos) values(p_sesion,p_ced,v_month,v_points);
 select count(*) into v_count from public.mecanografia_sesiones where cedula=p_ced and fecha_local=v_today and finalizada_en is not null;
 return jsonb_build_object('ppm',v_ppm,'speed',v_speed,'points_earned',v_points,'sessions_today',v_count,'sessions_remaining',greatest(0,30-v_count),'words',v_session.palabras);
end $$;
notify pgrst,'reload schema';