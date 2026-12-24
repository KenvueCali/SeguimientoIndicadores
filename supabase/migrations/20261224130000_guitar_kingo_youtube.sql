-- Guitar KINGO: canciones YouTube, secuencias de notas y partidas.
-- Aplicado al proyecto Supabase de producción durante el desarrollo de esta rama.
create table if not exists public.guitar_kingo_canciones (
 id uuid primary key default gen_random_uuid(),
 titulo text not null check (length(trim(titulo)) between 2 and 120),
 youtube_id text not null check (youtube_id ~ '^[A-Za-z0-9_-]{11}$'),
 bpm integer not null check (bpm between 40 and 240),
 dificultad text not null default 'medio' check (dificultad in ('facil','medio','dificil')),
 notas jsonb not null default '[]'::jsonb check (jsonb_typeof(notas)='array'),
 puntos_por_partida integer not null default 10 check (puntos_por_partida between 0 and 1000),
 inicia_en timestamptz not null,
 termina_en timestamptz not null,
 estado text not null default 'borrador' check (estado in ('borrador','programada','publicada','pausada','finalizada')),
 grupos text[] not null default '{}',
 creada_en timestamptz not null default now(),
 actualizada_en timestamptz not null default now(),
 constraint guitar_kingo_fechas_validas check (termina_en > inicia_en)
);
create index if not exists guitar_kingo_disponibilidad_idx on public.guitar_kingo_canciones(estado,inicia_en,termina_en);
create table if not exists public.guitar_kingo_sesiones (
 id uuid primary key default gen_random_uuid(),
 partida_id uuid not null unique references public.sala_juegos_partidas(id) on delete cascade,
 cancion_id uuid not null references public.guitar_kingo_canciones(id),
 cedula text not null references public.usuarios(cedula) on delete cascade,
 notas_totales integer not null default 0,
 duracion_ms bigint not null default 0,
 iniciada_en timestamptz not null default now(),
 finalizada_en timestamptz,
 puntaje integer,
 aciertos integer,
 fallos integer,
 puntos_otorgados integer not null default 0
);
create index if not exists guitar_kingo_sesiones_user_date_idx on public.guitar_kingo_sesiones(cedula,iniciada_en desc);
create table if not exists public.guitar_kingo_recompensas (
 id uuid primary key default gen_random_uuid(),
 sesion_id uuid not null unique references public.guitar_kingo_sesiones(id) on delete cascade,
 cedula text not null references public.usuarios(cedula) on delete cascade,
 puntos integer not null check (puntos >= 0),
 creada_en timestamptz not null default now()
);
alter table public.guitar_kingo_canciones enable row level security;
alter table public.guitar_kingo_sesiones enable row level security;
alter table public.guitar_kingo_recompensas enable row level security;
revoke all on public.guitar_kingo_canciones,public.guitar_kingo_sesiones,public.guitar_kingo_recompensas from anon,authenticated;

create or replace function public.guitar_kingo_admin_estado(p_admin text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
begin
 perform public._admin(p_admin);
 return jsonb_build_object('songs',coalesce((select jsonb_agg(jsonb_build_object(
 'id',id,'title',titulo,'youtube_id',youtube_id,'bpm',bpm,'difficulty',dificultad,'notes',notas,
 'points',puntos_por_partida,'starts_at',inicia_en,'ends_at',termina_en,'status',estado,'groups',grupos
 ) order by creada_en desc) from public.guitar_kingo_canciones),'[]'::jsonb));
end $$;

create or replace function public.guitar_kingo_admin_guardar(
 p_admin text,p_id uuid,p_titulo text,p_youtube_id text,p_bpm integer,p_dificultad text,
 p_notas jsonb,p_puntos integer,p_inicia_en timestamptz,p_termina_en timestamptz,
 p_estado text,p_grupos text[] default '{}'
) returns uuid language plpgsql security definer set search_path=public,extensions as $$
declare v_id uuid:=coalesce(p_id,gen_random_uuid()); v_note jsonb;
begin
 perform public._admin(p_admin);
 if length(trim(coalesce(p_titulo,''))) not between 2 and 120 then raise exception 'El título debe tener entre 2 y 120 caracteres'; end if;
 if coalesce(p_youtube_id,'') !~ '^[A-Za-z0-9_-]{11}$' then raise exception 'El enlace de YouTube no es válido'; end if;
 if p_bpm not between 40 and 240 then raise exception 'El BPM debe estar entre 40 y 240'; end if;
 if p_dificultad not in ('facil','medio','dificil') then raise exception 'Dificultad no válida'; end if;
 if jsonb_typeof(p_notas)<>'array' or jsonb_array_length(p_notas)>5000 then raise exception 'Secuencia de notas no válida'; end if;
 for v_note in select value from jsonb_array_elements(p_notas) loop
   if coalesce((v_note->>'time')::numeric,-1)<0 or coalesce((v_note->>'lane')::integer,-1) not between 0 and 3 then raise exception 'Hay notas con posición o carril no válido'; end if;
 end loop;
 if p_puntos not between 0 and 1000 then raise exception 'Los puntos deben estar entre 0 y 1000'; end if;
 if p_inicia_en is null or p_termina_en is null or p_termina_en<=p_inicia_en then raise exception 'Configura un periodo de disponibilidad válido'; end if;
 if p_estado not in ('borrador','programada','publicada','pausada','finalizada') then raise exception 'Estado no válido'; end if;
 insert into public.guitar_kingo_canciones(id,titulo,youtube_id,bpm,dificultad,notas,puntos_por_partida,inicia_en,termina_en,estado,grupos,actualizada_en)
 values(v_id,trim(p_titulo),p_youtube_id,p_bpm,p_dificultad,p_notas,p_puntos,p_inicia_en,p_termina_en,p_estado,coalesce(p_grupos,'{}'),now())
 on conflict(id) do update set titulo=excluded.titulo,youtube_id=excluded.youtube_id,bpm=excluded.bpm,dificultad=excluded.dificultad,
 notas=excluded.notas,puntos_por_partida=excluded.puntos_por_partida,inicia_en=excluded.inicia_en,termina_en=excluded.termina_en,
 estado=excluded.estado,grupos=excluded.grupos,actualizada_en=now();
 return v_id;
end $$;

create or replace function public.guitar_kingo_usuario_estado(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
begin
 perform public._user(p_ced,p_clave);
 if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en este juego'; end if;
 return jsonb_build_object('songs',coalesce((select jsonb_agg(jsonb_build_object(
 'id',id,'title',titulo,'youtube_id',youtube_id,'bpm',bpm,'difficulty',dificultad,'points',puntos_por_partida,
 'starts_at',inicia_en,'ends_at',termina_en
 ) order by inicia_en) from public.guitar_kingo_canciones
 where estado in ('publicada','programada') and now()>=inicia_en and now()<termina_en
 and (cardinality(grupos)=0 or exists(select 1 from unnest(grupos) g where g=p_ced))),
 '[]'::jsonb));
end $$;

create or replace function public.guitar_kingo_iniciar(p_ced text,p_clave text,p_cancion uuid)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_song public.guitar_kingo_canciones%rowtype; v_partida uuid; v_session uuid; v_duration bigint;
begin
 perform public._user(p_ced,p_clave);
 perform pg_advisory_xact_lock(hashtext(p_ced));
 select * into v_song from public.guitar_kingo_canciones
 where id=p_cancion and estado in ('publicada','programada') and now()>=inicia_en and now()<termina_en
 and (cardinality(grupos)=0 or p_ced=any(grupos)) for share;
 if v_song.id is null then raise exception 'Esta canción no está disponible en este momento'; end if;
 select coalesce(max((value->>'time')::bigint),0) into v_duration from jsonb_array_elements(v_song.notas);
 insert into public.sala_juegos_partidas(cedula) values(p_ced) returning id into v_partida;
 insert into public.guitar_kingo_sesiones(partida_id,cancion_id,cedula,notas_totales,duracion_ms) values(v_partida,v_song.id,p_ced,jsonb_array_length(v_song.notas),v_duration) returning id into v_session;
 return jsonb_build_object('session_id',v_session,'partida_id',v_partida,'song',jsonb_build_object(
 'id',v_song.id,'title',v_song.titulo,'youtube_id',v_song.youtube_id,'bpm',v_song.bpm,'difficulty',v_song.dificultad,'notes',v_song.notas));
end $$;

create or replace function public.guitar_kingo_finalizar(
 p_ced text,p_clave text,p_sesion uuid,p_puntaje integer,p_aciertos integer,p_fallos integer
) returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_s public.guitar_kingo_sesiones%rowtype; v_song public.guitar_kingo_canciones%rowtype;
 v_elapsed numeric; v_reward integer:=0; v_today integer:=0; v_month text:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
begin
 perform public._user(p_ced,p_clave);
 perform pg_advisory_xact_lock(hashtext(p_ced));
 select * into v_s from public.guitar_kingo_sesiones where id=p_sesion and cedula=p_ced and finalizada_en is null for update;
 if v_s.id is null then raise exception 'La partida no existe o ya fue cerrada'; end if;
 select * into v_song from public.guitar_kingo_canciones where id=v_s.cancion_id;
 v_elapsed:=extract(epoch from (clock_timestamp()-v_s.iniciada_en));
 if v_elapsed<greatest(10,(v_s.duracion_ms::numeric/1000)-3) then raise exception 'Debes completar la canción antes de guardar el resultado'; end if;
 if p_puntaje is null or p_puntaje<0 or p_puntaje>v_s.notas_totales*100
 or p_aciertos is null or p_aciertos<0 or p_aciertos>v_s.notas_totales
 or p_fallos is null or p_fallos<0 or p_fallos>v_s.notas_totales
 or p_aciertos+p_fallos>v_s.notas_totales then raise exception 'Resultado de partida no válido'; end if;
 select coalesce(sum(puntos),0)::integer into v_today from public.sala_juegos_recompensas
 where cedula=p_ced and (creada_en at time zone 'America/Bogota')::date=(now() at time zone 'America/Bogota')::date;
 if p_aciertos>0 then v_reward:=least(v_song.puntos_por_partida,greatest(0,100-v_today)); end if;
 update public.guitar_kingo_sesiones set finalizada_en=now(),puntaje=p_puntaje,aciertos=p_aciertos,fallos=p_fallos,puntos_otorgados=v_reward where id=p_sesion;
 update public.sala_juegos_partidas set finalizada_en=now(),puntaje=p_puntaje,puntos_otorgados=v_reward where id=v_s.partida_id;
 if v_reward>0 then
   insert into public.guitar_kingo_recompensas(sesion_id,cedula,puntos) values(p_sesion,p_ced,v_reward);
   insert into public.sala_juegos_recompensas(id,cedula,partida_id,mes,puntos)
   values(nextval('public.mecanografia_recompensas_id_seq'),p_ced,v_s.partida_id,v_month,v_reward);
 end if;
 return jsonb_build_object('score',p_puntaje,'hits',p_aciertos,'misses',p_fallos,'points_earned',v_reward,
 'points_today',v_today+v_reward,'points_remaining',greatest(0,100-v_today-v_reward),'month',v_month);
end $$;

revoke all on function public.guitar_kingo_admin_estado(text) from public,anon,authenticated;
revoke all on function public.guitar_kingo_admin_guardar(text,uuid,text,text,integer,text,jsonb,integer,timestamptz,timestamptz,text,text[]) from public,anon,authenticated;
revoke all on function public.guitar_kingo_usuario_estado(text,text) from public,anon,authenticated;
revoke all on function public.guitar_kingo_iniciar(text,text,uuid) from public,anon,authenticated;
revoke all on function public.guitar_kingo_finalizar(text,text,uuid,integer,integer,integer) from public,anon,authenticated;
grant execute on function public.guitar_kingo_admin_estado(text) to anon,authenticated;
grant execute on function public.guitar_kingo_admin_guardar(text,uuid,text,text,integer,text,jsonb,integer,timestamptz,timestamptz,text,text[]) to anon,authenticated;
grant execute on function public.guitar_kingo_usuario_estado(text,text) to anon,authenticated;
grant execute on function public.guitar_kingo_iniciar(text,text,uuid) to anon,authenticated;
grant execute on function public.guitar_kingo_finalizar(text,text,uuid,integer,integer,integer) to anon,authenticated;
create or replace function public.guitar_kingo_abandonar(p_ced text,p_clave text,p_sesion uuid)
returns void language plpgsql security definer set search_path=public,extensions as $$
declare v_s public.guitar_kingo_sesiones%rowtype;
begin
 perform public._user(p_ced,p_clave);
 select * into v_s from public.guitar_kingo_sesiones where id=p_sesion and cedula=p_ced and finalizada_en is null for update;
 if v_s.id is null then return; end if;
 update public.guitar_kingo_sesiones set finalizada_en=now(),puntaje=0,aciertos=0,fallos=notas_totales,puntos_otorgados=0 where id=p_sesion;
 update public.sala_juegos_partidas set finalizada_en=now(),puntaje=0,puntos_otorgados=0 where id=v_s.partida_id;
end $$;
revoke all on function public.guitar_kingo_abandonar(text,text,uuid) from public,anon,authenticated;
grant execute on function public.guitar_kingo_abandonar(text,text,uuid) to anon,authenticated;
