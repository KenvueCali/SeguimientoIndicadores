-- Reto de Mecanografía: oraciones administrables, límite fijo de 30 sesiones/día y recompensas.
create table if not exists public.mecanografia_config (
 id boolean primary key default true check(id),
 ppm_rapida integer not null default 35 check(ppm_rapida>0),
 ppm_media integer not null default 20 check(ppm_media>0 and ppm_media<ppm_rapida),
 puntos_rapida integer not null default 10 check(puntos_rapida>=0),
 puntos_media integer not null default 5 check(puntos_media>=0),
 puntos_lenta integer not null default 1 check(puntos_lenta>=0),
 sesiones_diarias integer not null default 30 check(sesiones_diarias between 1 and 500),
 actualizado_en timestamptz not null default now()
);
insert into public.mecanografia_config(id) values(true) on conflict(id) do nothing;
create table if not exists public.mecanografia_frases(
 id uuid primary key default gen_random_uuid(),frase text not null check(char_length(trim(frase)) between 5 and 1000),
 activa boolean not null default true,orden integer not null default 1,creada_en timestamptz not null default now(),actualizado_en timestamptz not null default now()
);
create index if not exists mecanografia_frases_activas_idx on public.mecanografia_frases(activa,orden);
create table if not exists public.mecanografia_sesiones(
 id uuid primary key default gen_random_uuid(),cedula text not null references public.usuarios(cedula),
 frase_id uuid references public.mecanografia_frases(id) on delete set null,frase text not null,
 palabras integer not null check(palabras>0),iniciada_en timestamptz not null default now(),finalizada_en timestamptz,
 ppm numeric(8,2),velocidad text,puntos integer not null default 0,
 fecha_local date not null default ((now() at time zone 'America/Bogota')::date),
 check((finalizada_en is null and ppm is null and velocidad is null and puntos=0) or
 (finalizada_en is not null and ppm is not null and velocidad in ('rapida','media','lenta')))
);
create index if not exists mecanografia_sesiones_dia_idx on public.mecanografia_sesiones(cedula,fecha_local,finalizada_en);
create table if not exists public.mecanografia_recompensas(
 id bigserial primary key,sesion_id uuid not null unique references public.mecanografia_sesiones(id) on delete cascade,
 cedula text not null references public.usuarios(cedula),mes text not null,puntos integer not null check(puntos>=0),creada_en timestamptz not null default now()
);
create index if not exists mecanografia_recompensas_ranking_idx on public.mecanografia_recompensas(cedula,mes);
alter table public.mecanografia_config enable row level security;
alter table public.mecanografia_frases enable row level security;
alter table public.mecanografia_sesiones enable row level security;
alter table public.mecanografia_recompensas enable row level security;
revoke all on public.mecanografia_config,public.mecanografia_frases,public.mecanografia_sesiones,public.mecanografia_recompensas from anon,authenticated;
grant select,insert,update,delete on public.mecanografia_config,public.mecanografia_frases,public.mecanografia_sesiones,public.mecanografia_recompensas to service_role;
grant usage,select on sequence public.mecanografia_recompensas_id_seq to service_role;

create or replace function public.mecanografia_usuario_estado(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_count integer;v_config public.mecanografia_config%rowtype;v_points integer;
begin
 perform public._user(p_ced,p_clave);
 if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en este reto';end if;
 select * into v_config from public.mecanografia_config where id=true;
 select count(*) into v_count from public.mecanografia_sesiones where cedula=p_ced and fecha_local=(now() at time zone 'America/Bogota')::date and finalizada_en is not null;
 select coalesce(sum(puntos),0) into v_points from public.mecanografia_recompensas where cedula=p_ced;
 return jsonb_build_object('sessions_today',v_count,'sessions_limit',30,'sessions_remaining',greatest(0,30-v_count),'points_total',v_points,
 'fast_ppm',v_config.ppm_rapida,'medium_ppm',v_config.ppm_media,'fast_points',v_config.puntos_rapida,'medium_points',v_config.puntos_media,'slow_points',v_config.puntos_lenta,
 'active',(select count(*)>0 from public.mecanografia_frases where activa));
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
declare v_session public.mecanografia_sesiones%rowtype;v_config public.mecanografia_config%rowtype;v_elapsed numeric;v_ppm numeric;v_speed text;v_points integer;v_count integer;v_month text;
begin
 perform public._user(p_ced,p_clave);
 if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en este reto';end if;
 perform pg_advisory_xact_lock(hashtext('mecanografia:'||p_ced));
 select * into v_session from public.mecanografia_sesiones where id=p_sesion and cedula=p_ced and finalizada_en is null for update;
 if v_session.id is null then raise exception 'La sesión no existe o ya fue cerrada';end if;
 if regexp_replace(lower(trim(coalesce(p_texto,''))),'\s+',' ','g')<>regexp_replace(lower(trim(v_session.frase)),'\s+',' ','g') then raise exception 'El texto no coincide con la oración. Revisa los caracteres e inténtalo de nuevo';end if;
 v_elapsed:=extract(epoch from(clock_timestamp()-v_session.iniciada_en));
 if v_elapsed<1 then raise exception 'La sesión terminó demasiado rápido';end if;
 select * into v_config from public.mecanografia_config where id=true;
 select count(*) into v_count from public.mecanografia_sesiones where cedula=p_ced and fecha_local=(now() at time zone 'America/Bogota')::date and finalizada_en is not null;
 if v_count>=30 then raise exception 'Alcanzaste el límite diario de sesiones';end if;
 v_ppm:=round((v_session.palabras*60.0)/v_elapsed,2);
 if v_ppm>=v_config.ppm_rapida then v_speed:='rapida';v_points:=v_config.puntos_rapida;
 elsif v_ppm>=v_config.ppm_media then v_speed:='media';v_points:=v_config.puntos_media;
 else v_speed:='lenta';v_points:=v_config.puntos_lenta;end if;
 update public.mecanografia_sesiones set finalizada_en=clock_timestamp(),ppm=v_ppm,velocidad=v_speed,puntos=v_points where id=p_sesion;
 v_month:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
 insert into public.mecanografia_recompensas(sesion_id,cedula,mes,puntos) values(p_sesion,p_ced,v_month,v_points);
 select count(*) into v_count from public.mecanografia_sesiones where cedula=p_ced and fecha_local=(now() at time zone 'America/Bogota')::date and finalizada_en is not null;
 return jsonb_build_object('ppm',v_ppm,'speed',v_speed,'points_earned',v_points,'sessions_today',v_count,'sessions_remaining',greatest(0,30-v_count),'words',v_session.palabras);
end $$;

create or replace function public.mecanografia_admin_estado(p_admin text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_config public.mecanografia_config%rowtype;
begin perform public._admin(p_admin);select * into v_config from public.mecanografia_config where id=true;
 return jsonb_build_object('config',to_jsonb(v_config),'phrases',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'phrase',frase,'active',activa,'order',orden) order by orden,creada_en),'[]'::jsonb) from public.mecanografia_frases));
end $$;

create or replace function public.mecanografia_admin_frase_guardar(p_admin text,p_id uuid,p_frase text,p_orden integer,p_activa boolean)
returns uuid language plpgsql security definer set search_path=public,extensions as $$
declare v_id uuid;
begin perform public._admin(p_admin);
 if length(trim(coalesce(p_frase,'')))<5 or length(p_frase)>1000 then raise exception 'La oración debe tener entre 5 y 1000 caracteres';end if;
 if p_orden is null or p_orden<1 then raise exception 'El orden debe ser mayor que cero';end if;
 if p_id is null then insert into public.mecanografia_frases(frase,orden,activa) values(trim(p_frase),p_orden,coalesce(p_activa,true)) returning id into v_id;
 else update public.mecanografia_frases set frase=trim(p_frase),orden=p_orden,activa=coalesce(p_activa,true),actualizado_en=now() where id=p_id returning id into v_id;if v_id is null then raise exception 'Oración no encontrada';end if;end if;
 return v_id;
end $$;

create or replace function public.mecanografia_admin_config_guardar(p_admin text,p_ppm_rapida integer,p_ppm_media integer,p_puntos_rapida integer,p_puntos_media integer,p_puntos_lenta integer)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
begin perform public._admin(p_admin);
 if p_ppm_media<1 or p_ppm_rapida<=p_ppm_media then raise exception 'La velocidad rápida debe ser mayor que la velocidad media';end if;
 if least(p_puntos_rapida,p_puntos_media,p_puntos_lenta)<0 or greatest(p_puntos_rapida,p_puntos_media,p_puntos_lenta)>1000 then raise exception 'Los puntos deben estar entre 0 y 1000';end if;
 update public.mecanografia_config set ppm_rapida=p_ppm_rapida,ppm_media=p_ppm_media,puntos_rapida=p_puntos_rapida,puntos_media=p_puntos_media,puntos_lenta=p_puntos_lenta,actualizado_en=now() where id=true;
 return (select to_jsonb(c) from public.mecanografia_config c where id=true);
end $$;

create or replace function public._ranking(p_mes text)
returns table(cedula text,nombre text,puntos bigint) language sql security definer set search_path=public as $function$
 select u.cedula,u.nombre,
 coalesce((select sum(i.puntos) from public.registros r join public.indicadores i on i.id=r.indicador_id where r.cedula=u.cedula and r.cumplido and to_char(r.fecha,'YYYY-MM')=p_mes),0)
 +coalesce((select sum(p.puntos) from public.postulaciones p where p.cedula=u.cedula and p.estado='aprobada' and p.mes=p_mes),0)
 +coalesce((select sum(mi.puntos) from public.misiones_completadas mc join public.misiones mi on mi.id=mc.mision_id where mc.cedula=u.cedula and mc.estado='aprobada' and to_char(mc.validada_en at time zone 'America/Bogota','YYYY-MM')=p_mes),0)
 +coalesce((select sum(sr.puntos) from public.sala_juegos_recompensas sr where sr.cedula=u.cedula and sr.mes=p_mes),0)
 +coalesce((select sum(ap.puntos) from public.ajustes_puntos_admin ap where ap.cedula=u.cedula and ap.mes=p_mes),0)
 +coalesce((select sum(mr.puntos) from public.mecanografia_recompensas mr where mr.cedula=u.cedula and mr.mes=p_mes),0)
 from public.usuarios u where u.rol<>'creador';
$function$;
grant execute on function public.mecanografia_usuario_estado(text,text),public.mecanografia_iniciar_sesion(text,text),public.mecanografia_finalizar_sesion(text,text,uuid,text),public.mecanografia_admin_estado(text),public.mecanografia_admin_frase_guardar(text,uuid,text,integer,boolean),public.mecanografia_admin_config_guardar(text,integer,integer,integer,integer,integer) to anon,authenticated;
grant execute on function public._ranking(text) to anon,authenticated;
notify pgrst,'reload schema';
