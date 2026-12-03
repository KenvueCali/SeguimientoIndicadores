-- Permite reanudar una sesión de mecanografía abierta tras actualizar la página.
create or replace function public.mecanografia_iniciar_sesion(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_count integer;v_phrase public.mecanografia_frases%rowtype;v_session uuid;v_words integer;v_open public.mecanografia_sesiones%rowtype;
begin
 perform public._user(p_ced,p_clave);
 if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en este reto';end if;
 perform pg_advisory_xact_lock(hashtext('mecanografia:'||p_ced));
 delete from public.mecanografia_sesiones where cedula=p_ced and finalizada_en is null and iniciada_en<now()-interval '15 minutes';
 select count(*) into v_count from public.mecanografia_sesiones where cedula=p_ced and fecha_local=(now() at time zone 'America/Bogota')::date and finalizada_en is not null;
 if v_count>=30 then raise exception 'Ya completaste las 30 sesiones permitidas para hoy';end if;
 select * into v_open from public.mecanografia_sesiones where cedula=p_ced and finalizada_en is null order by iniciada_en desc limit 1;
 if v_open.id is not null then return jsonb_build_object('session_id',v_open.id,'phrase',v_open.frase,'words',v_open.palabras,'started_at',v_open.iniciada_en,'sessions_today',v_count,'sessions_remaining',30-v_count,'resumed',true);end if;
 select * into v_phrase from public.mecanografia_frases where activa order by random() limit 1;
 if v_phrase.id is null then raise exception 'No hay oraciones activas disponibles. Vuelve más tarde';end if;
 v_words:=array_length(regexp_split_to_array(trim(v_phrase.frase),'\s+'),1);
 insert into public.mecanografia_sesiones(cedula,frase_id,frase,palabras) values(p_ced,v_phrase.id,v_phrase.frase,v_words) returning id into v_session;
 return jsonb_build_object('session_id',v_session,'phrase',v_phrase.frase,'words',v_words,'started_at',now(),'sessions_today',v_count,'sessions_remaining',30-v_count,'resumed',false);
end $$;
notify pgrst,'reload schema';