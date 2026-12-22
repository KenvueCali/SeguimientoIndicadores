-- Surf KINGO: motor de partidas individual, récords, recompensas y podio diario.
-- Mantiene aislados los resultados de Flappy Bird y reutiliza el cálculo central de puntos.

create table if not exists public.surf_kingo_config (
  id boolean primary key default true check (id),
  activo boolean not null default true,
  duracion_segundos integer not null default 120 check (duracion_segundos between 30 and 180),
  limite_partidas_diarias integer not null default 20 check (limite_partidas_diarias between 1 and 100),
  limite_puntos_diarios integer not null default 100 check (limite_puntos_diarios between 0 and 1000),
  recompensas jsonb not null default '[{"min":250,"points":5},{"min":500,"points":10},{"min":750,"points":15},{"min":1000,"points":20}]'::jsonb,
  premios_podio jsonb not null default '[100,60,30]'::jsonb,
  actualizado_en timestamptz not null default now()
);

insert into public.surf_kingo_config(id) values(true) on conflict(id) do nothing;

create table if not exists public.surf_kingo_sesiones (
  id uuid primary key default gen_random_uuid(),
  cedula text not null references public.usuarios(cedula) on delete cascade,
  iniciada_en timestamptz not null default clock_timestamp(),
  finalizada_en timestamptz,
  fecha_local date not null default (now() at time zone 'America/Bogota')::date,
  estado text not null default 'activa' check (estado in ('activa','finalizada','abandonada')),
  puntaje integer not null default 0 check (puntaje >= 0),
  distancia integer not null default 0 check (distancia >= 0),
  trucos integer not null default 0 check (trucos >= 0),
  eventos jsonb not null default '[]'::jsonb,
  motivo_fin text check (motivo_fin is null or motivo_fin in ('caida','tiempo'))
);

create index if not exists surf_kingo_sesiones_fecha_score_idx
  on public.surf_kingo_sesiones(fecha_local, puntaje desc)
  where estado='finalizada';
create index if not exists surf_kingo_sesiones_cedula_fecha_idx
  on public.surf_kingo_sesiones(cedula, fecha_local);

create table if not exists public.surf_kingo_records (
  cedula text primary key references public.usuarios(cedula) on delete cascade,
  mejor_puntaje integer not null default 0 check (mejor_puntaje >= 0),
  ultimo_puntaje integer not null default 0 check (ultimo_puntaje >= 0),
  mejor_distancia integer not null default 0 check (mejor_distancia >= 0),
  partidas integer not null default 0 check (partidas >= 0),
  actualizado_en timestamptz not null default now(),
  mejorado_en timestamptz
);

create table if not exists public.surf_kingo_recompensas (
  id bigint generated always as identity primary key,
  cedula text not null references public.usuarios(cedula) on delete cascade,
  sesion_id uuid references public.surf_kingo_sesiones(id) on delete set null,
  tipo text not null check (tipo in ('record','podio')),
  umbral integer,
  posicion integer,
  fecha_podio date,
  mes text not null,
  puntos integer not null default 0 check (puntos >= 0),
  creada_en timestamptz not null default now(),
  constraint surf_kingo_reward_shape check (
    (tipo='record' and umbral is not null and posicion is null and fecha_podio is null)
    or
    (tipo='podio' and umbral is null and posicion between 1 and 3 and fecha_podio is not null)
  )
);

create unique index if not exists surf_kingo_record_reward_once
  on public.surf_kingo_recompensas(cedula, umbral) where tipo='record';
create unique index if not exists surf_kingo_podium_reward_once
  on public.surf_kingo_recompensas(fecha_podio, cedula) where tipo='podio';
create index if not exists surf_kingo_rewards_month_idx
  on public.surf_kingo_recompensas(cedula, mes);

create table if not exists public.surf_kingo_podios_cerrados (
  fecha date primary key,
  cerrado_por text not null default 'Administrador',
  cerrado_en timestamptz not null default now()
);

alter table public.surf_kingo_config enable row level security;
alter table public.surf_kingo_sesiones enable row level security;
alter table public.surf_kingo_records enable row level security;
alter table public.surf_kingo_recompensas enable row level security;
alter table public.surf_kingo_podios_cerrados enable row level security;

revoke all on public.surf_kingo_config, public.surf_kingo_sesiones,
  public.surf_kingo_records, public.surf_kingo_recompensas,
  public.surf_kingo_podios_cerrados from anon, authenticated;

create or replace function public.surf_kingo_usuario(p_ced text, p_clave text)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare
  v_cfg public.surf_kingo_config%rowtype;
  v_rec public.surf_kingo_records%rowtype;
  v_today date := (now() at time zone 'America/Bogota')::date;
  v_month text := to_char(now() at time zone 'America/Bogota','YYYY-MM');
  v_sessions integer;
  v_points integer;
  v_ranking jsonb;
begin
  perform public._user(p_ced,p_clave);
  if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then
    raise exception 'El perfil creador no participa en Surf KINGO';
  end if;
  select * into v_cfg from public.surf_kingo_config where id=true;
  select * into v_rec from public.surf_kingo_records where cedula=p_ced;
  select count(*) into v_sessions from public.surf_kingo_sesiones
    where cedula=p_ced and fecha_local=v_today;
  select coalesce(sum(puntos),0)::integer into v_points
    from public.surf_kingo_recompensas
    where cedula=p_ced and creada_en at time zone 'America/Bogota' >= v_today::timestamp
      and creada_en at time zone 'America/Bogota' < (v_today+1)::timestamp;
  select coalesce(jsonb_agg(x order by x.puntaje desc,x.nombre),'[]'::jsonb) into v_ranking
  from (
    select u.cedula,u.nombre,max(s.puntaje) as puntaje
    from public.surf_kingo_sesiones s
    join public.usuarios u on u.cedula=s.cedula
    where s.fecha_local=v_today and s.estado='finalizada'
    group by u.cedula,u.nombre
    order by max(s.puntaje) desc,u.nombre
    limit 10
  ) x;
  return jsonb_build_object(
    'activo',coalesce(v_cfg.activo,false),
    'duracion_segundos',coalesce(v_cfg.duracion_segundos,120),
    'limite_partidas_diarias',coalesce(v_cfg.limite_partidas_diarias,20),
    'limite_puntos_diarios',coalesce(v_cfg.limite_puntos_diarios,100),
    'record',coalesce(v_rec.mejor_puntaje,0),
    'last_score',coalesce(v_rec.ultimo_puntaje,0),
    'best_distance',coalesce(v_rec.mejor_distancia,0),
    'sessions',coalesce(v_rec.partidas,0),
    'sessions_today',v_sessions,
    'sessions_remaining',greatest(0,coalesce(v_cfg.limite_partidas_diarias,20)-v_sessions),
    'points_today',v_points,
    'points_month',(select coalesce(sum(puntos),0) from public.surf_kingo_recompensas where cedula=p_ced and mes=v_month),
    'daily_ranking',v_ranking
  );
end;
$function$;

create or replace function public.surf_kingo_iniciar_partida(p_ced text, p_clave text)
returns uuid
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare
  v_cfg public.surf_kingo_config%rowtype;
  v_id uuid;
  v_today date := (now() at time zone 'America/Bogota')::date;
  v_count integer;
begin
  perform public._user(p_ced,p_clave);
  if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then
    raise exception 'El perfil creador no participa en Surf KINGO';
  end if;
  perform pg_advisory_xact_lock(hashtext('surf-kingo:'||p_ced));
  select * into v_cfg from public.surf_kingo_config where id=true;
  if not coalesce(v_cfg.activo,false) then raise exception 'Surf KINGO está temporalmente desactivado'; end if;
  update public.surf_kingo_sesiones set estado='abandonada',finalizada_en=clock_timestamp()
    where cedula=p_ced and estado='activa'
      and iniciada_en < clock_timestamp()-interval '10 minutes';
  if exists(select 1 from public.surf_kingo_sesiones where cedula=p_ced and estado='activa') then
    raise exception 'Ya tienes una partida de Surf KINGO en curso';
  end if;
  select count(*) into v_count from public.surf_kingo_sesiones
    where cedula=p_ced and fecha_local=v_today;
  if v_count>=v_cfg.limite_partidas_diarias then
    raise exception 'Alcanzaste el límite diario de partidas de Surf KINGO';
  end if;
  insert into public.surf_kingo_sesiones(cedula,fecha_local) values(p_ced,v_today) returning id into v_id;
  return v_id;
end;
$function$;

create or replace function public.surf_kingo_finalizar_partida(
  p_ced text, p_clave text, p_sesion uuid, p_eventos jsonb, p_motivo text
)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare
  v_cfg public.surf_kingo_config%rowtype;
  v_game public.surf_kingo_sesiones%rowtype;
  v_record public.surf_kingo_records%rowtype;
  v_event jsonb;
  v_elapsed numeric;
  v_effective numeric;
  v_t integer;
  v_prev_t integer := -2000;
  v_tricks integer := 0;
  v_distance integer;
  v_score integer;
  v_threshold integer;
  v_reward integer := 0;
  v_daily integer := 0;
  v_new_record boolean := false;
  v_month text := to_char(now() at time zone 'America/Bogota','YYYY-MM');
begin
  perform public._user(p_ced,p_clave);
  if p_motivo is null or p_motivo not in ('caida','tiempo') then raise exception 'Motivo de finalización no válido'; end if;
  if p_eventos is null or jsonb_typeof(p_eventos)<>'array' or jsonb_array_length(p_eventos)>200 then
    raise exception 'Registro de maniobras no válido';
  end if;
  perform pg_advisory_xact_lock(hashtext('surf-kingo:'||p_ced));
  select * into v_cfg from public.surf_kingo_config where id=true;
  select * into v_game from public.surf_kingo_sesiones
    where id=p_sesion and cedula=p_ced and estado='activa' for update;
  if v_game.id is null then raise exception 'La partida no existe o ya fue finalizada'; end if;
  v_elapsed:=extract(epoch from(clock_timestamp()-v_game.iniciada_en));
  if v_elapsed<3 then raise exception 'La partida terminó demasiado rápido'; end if;
  if v_elapsed>coalesce(v_cfg.duracion_segundos,120)+20 then
    raise exception 'La sesión superó el tiempo máximo permitido';
  end if;
  v_effective:=least(v_elapsed,coalesce(v_cfg.duracion_segundos,120));
  if p_motivo='tiempo' and v_elapsed < coalesce(v_cfg.duracion_segundos,120)-1 then
    raise exception 'La partida aún no alcanza su duración máxima';
  end if;
  for v_event in select value from jsonb_array_elements(p_eventos) loop
    if coalesce(v_event->>'type','')<>'trick' then raise exception 'Evento de maniobra no reconocido'; end if;
    if coalesce(v_event->>'t','') !~ '^[0-9]{1,8}$' then raise exception 'Tiempo de maniobra no válido'; end if;
    v_t:=(v_event->>'t')::integer;
    if v_t<v_prev_t+1200 or v_t>(v_elapsed*1000)::integer then
      raise exception 'La secuencia de maniobras no es válida';
    end if;
    v_prev_t:=v_t;
    v_tricks:=v_tricks+1;
  end loop;
  if v_tricks>floor(v_effective/1.2)+1 then raise exception 'Cantidad de maniobras no válida'; end if;
  v_distance:=floor(v_effective*8)::integer;
  v_score:=floor(v_effective*5)::integer + v_tricks*100 + greatest(v_tricks-1,0)*25;
  select * into v_record from public.surf_kingo_records where cedula=p_ced for update;
  v_new_record:=v_score>coalesce(v_record.mejor_puntaje,0);
  select coalesce(sum(puntos),0)::integer into v_daily from public.surf_kingo_recompensas
    where cedula=p_ced and (creada_en at time zone 'America/Bogota')::date=(now() at time zone 'America/Bogota')::date;
  if v_new_record then
    select (r->>'min')::integer,(r->>'points')::integer into v_threshold,v_reward
    from jsonb_array_elements(coalesce(v_cfg.recompensas,'[]'::jsonb)) r
    where (r->>'min')::integer<=v_score
      and not exists(select 1 from public.surf_kingo_recompensas x
        where x.cedula=p_ced and x.tipo='record' and x.umbral=(r->>'min')::integer)
    order by (r->>'min')::integer desc limit 1;
    v_reward:=least(coalesce(v_reward,0),greatest(0,coalesce(v_cfg.limite_puntos_diarios,100)-v_daily));
  else
    v_reward:=0;
  end if;
  insert into public.surf_kingo_sesiones(id,cedula,iniciada_en,finalizada_en,fecha_local,estado,puntaje,distancia,trucos,eventos,motivo_fin)
  values(v_game.id,v_game.cedula,v_game.iniciada_en,clock_timestamp(),v_game.fecha_local,'finalizada',v_score,v_distance,v_tricks,p_eventos,p_motivo)
  on conflict(id) do update set finalizada_en=excluded.finalizada_en,estado='finalizada',
    puntaje=excluded.puntaje,distancia=excluded.distancia,trucos=excluded.trucos,
    eventos=excluded.eventos,motivo_fin=excluded.motivo_fin;
  insert into public.surf_kingo_records(cedula,mejor_puntaje,ultimo_puntaje,mejor_distancia,partidas,actualizado_en,mejorado_en)
  values(p_ced,v_score,v_score,v_distance,1,now(),case when v_new_record then now() else null end)
  on conflict(cedula) do update set
    mejor_puntaje=greatest(public.surf_kingo_records.mejor_puntaje,excluded.mejor_puntaje),
    ultimo_puntaje=excluded.ultimo_puntaje,
    mejor_distancia=greatest(public.surf_kingo_records.mejor_distancia,excluded.mejor_distancia),
    partidas=public.surf_kingo_records.partidas+1,
    actualizado_en=now(),
    mejorado_en=case when v_new_record then now() else public.surf_kingo_records.mejorado_en end;
  if v_reward>0 and v_threshold is not null then
    insert into public.surf_kingo_recompensas(cedula,sesion_id,tipo,umbral,mes,puntos)
    values(p_ced,p_sesion,'record',v_threshold,v_month,v_reward)
    on conflict do nothing;
  end if;
  select * into v_record from public.surf_kingo_records where cedula=p_ced;
  return jsonb_build_object(
    'score',v_score,'distance',v_distance,'tricks',v_tricks,
    'record',v_record.mejor_puntaje,'new_record',v_new_record,
    'points_earned',coalesce(v_reward,0),'reward_threshold',v_threshold,
    'points_today',v_daily+coalesce(v_reward,0),
    'points_daily_remaining',greatest(0,coalesce(v_cfg.limite_puntos_diarios,100)-v_daily-coalesce(v_reward,0)),
    'sessions',v_record.partidas,'reason',p_motivo
  );
end;
$function$;

create or replace function public.surf_kingo_admin_estado(p_admin text)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare
  v_cfg public.surf_kingo_config%rowtype;
  v_today date := (now() at time zone 'America/Bogota')::date;
  v_ranking jsonb;
begin
  perform public._admin(p_admin);
  select * into v_cfg from public.surf_kingo_config where id=true;
  select coalesce(jsonb_agg(x order by x.puntaje desc,x.nombre),'[]'::jsonb) into v_ranking
  from (
    select u.nombre,u.cedula,max(s.puntaje) as puntaje,count(*) as partidas
    from public.surf_kingo_sesiones s join public.usuarios u on u.cedula=s.cedula
    where s.fecha_local=v_today and s.estado='finalizada'
    group by u.nombre,u.cedula order by max(s.puntaje) desc,u.nombre limit 20
  ) x;
  return jsonb_build_object(
    'config',to_jsonb(v_cfg),
    'today_ranking',v_ranking,
    'yesterday_closed',exists(select 1 from public.surf_kingo_podios_cerrados where fecha=v_today-1)
  );
end;
$function$;

create or replace function public.surf_kingo_admin_guardar_config(p_admin text,p_config jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare
  v_rewards jsonb;
  v_podium jsonb;
  v_duration integer;
  v_sessions integer;
  v_points integer;
begin
  perform public._admin(p_admin);
  if p_config is null or jsonb_typeof(p_config)<>'object' then raise exception 'Configuración no válida'; end if;
  v_duration:=(p_config->>'duracion_segundos')::integer;
  v_sessions:=(p_config->>'limite_partidas_diarias')::integer;
  v_points:=(p_config->>'limite_puntos_diarios')::integer;
  v_rewards:=p_config->'recompensas';
  v_podium:=p_config->'premios_podio';
  if v_duration not between 30 and 180 then raise exception 'La duración debe estar entre 30 y 180 segundos'; end if;
  if v_sessions not between 1 and 100 then raise exception 'El límite diario debe estar entre 1 y 100 partidas'; end if;
  if v_points not between 0 and 1000 then raise exception 'El límite de puntos debe estar entre 0 y 1000'; end if;
  if v_rewards is null or jsonb_typeof(v_rewards)<>'array' or jsonb_array_length(v_rewards)>10 then raise exception 'La tabla de recompensas debe ser una lista de máximo 10 rangos'; end if;
  if exists(
    select 1
    from jsonb_array_elements(v_rewards) as item(value)
    where coalesce(item.value->>'min','') !~ '^[0-9]+$'
       or coalesce(item.value->>'points','') !~ '^[0-9]+$'
       or (item.value->>'min')::integer < 1
       or (item.value->>'min')::integer > 100000
       or (item.value->>'points')::integer < 0
       or (item.value->>'points')::integer > 1000
  ) then
    raise exception 'Hay rangos de puntuación o puntos fuera de los límites permitidos';
  end if;
  if v_podium is null or jsonb_typeof(v_podium)<>'array' or jsonb_array_length(v_podium)<>3
    or exists(
      select 1 from jsonb_array_elements_text(v_podium) as item(value)
      where item.value !~ '^[0-9]{1,5}$' or item.value::integer > 10000
    ) then
    raise exception 'Configura exactamente tres premios de podio entre 0 y 10000 puntos';
  end if;
  update public.surf_kingo_config set
    activo=coalesce((p_config->>'activo')::boolean,true),
    duracion_segundos=v_duration,
    limite_partidas_diarias=v_sessions,
    limite_puntos_diarios=v_points,
    recompensas=v_rewards,
    premios_podio=v_podium,
    actualizado_en=now()
  where id=true;
  return public.surf_kingo_admin_estado(p_admin);
end;
$function$;

create or replace function public.surf_kingo_admin_cerrar_dia(p_admin text,p_fecha date)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare
  v_cfg public.surf_kingo_config%rowtype;
  v_row record;
  v_position integer:=0;
  v_base_points integer;
  v_daily integer;
  v_award integer;
  v_month text:=to_char(p_fecha,'YYYY-MM');
  v_today date:=(now() at time zone 'America/Bogota')::date;
  v_awarded jsonb:='[]'::jsonb;
begin
  perform public._admin(p_admin);
  if p_fecha is null or p_fecha>=v_today then raise exception 'Solo puedes cerrar podios de días anteriores'; end if;
  perform pg_advisory_xact_lock(hashtext('surf-kingo-podium:'||p_fecha::text));
  if exists(select 1 from public.surf_kingo_podios_cerrados where fecha=p_fecha) then
    raise exception 'El podio de esa fecha ya fue cerrado';
  end if;
  select * into v_cfg from public.surf_kingo_config where id=true;
  insert into public.surf_kingo_podios_cerrados(fecha) values(p_fecha);
  for v_row in
    select u.cedula,u.nombre,max(s.puntaje) as puntaje
    from public.surf_kingo_sesiones s join public.usuarios u on u.cedula=s.cedula
    where s.fecha_local=p_fecha and s.estado='finalizada'
    group by u.cedula,u.nombre
    order by max(s.puntaje) desc,u.nombre
    limit 3
  loop
    v_position:=v_position+1;
    v_base_points:=coalesce((v_cfg.premios_podio->>(v_position-1))::integer,0);
    select coalesce(sum(puntos),0)::integer into v_daily from public.surf_kingo_recompensas
      where cedula=v_row.cedula and (creada_en at time zone 'America/Bogota')::date=v_today;
    v_award:=least(v_base_points,greatest(0,v_cfg.limite_puntos_diarios-v_daily));
    insert into public.surf_kingo_recompensas(cedula,tipo,posicion,fecha_podio,mes,puntos)
      values(v_row.cedula,'podio',v_position,p_fecha,v_month,v_award);
    v_awarded:=v_awarded||jsonb_build_array(jsonb_build_object(
      'position',v_position,'cedula',v_row.cedula,'name',v_row.nombre,'score',v_row.puntaje,'points',v_award
    ));
  end loop;
  return jsonb_build_object('date',p_fecha,'awarded',v_awarded);
end;
$function$;

-- El ranking y Mi panel ya consumen esta función: sumar aquí integra Surf sin duplicar el ranking.
create or replace function public._puntos_juegos_mes(p_ced text,p_mes text)
returns bigint
language sql
stable
set search_path to 'public'
as $function$
  select
    coalesce((
      select sum(sr.puntos)::bigint
      from public.sala_juegos_recompensas sr
      where sr.cedula=p_ced and sr.mes=p_mes
        and not exists (
          select 1 from public.rompecabezas_completados rc
          where rc.partida_id=sr.partida_id
        )
    ),0)
    +
    coalesce((
      select sum(rc.puntos+rc.legacy_extra_puntos)::bigint
      from public.rompecabezas_completados rc
      where rc.cedula=p_ced
        and to_char(rc.completado_en at time zone 'America/Bogota','YYYY-MM')=p_mes
    ),0)
    +
    coalesce((
      select sum(sk.puntos)::bigint
      from public.surf_kingo_recompensas sk
      where sk.cedula=p_ced and sk.mes=p_mes
    ),0);
$function$;

revoke all on function public.surf_kingo_usuario(text,text) from public;
revoke all on function public.surf_kingo_iniciar_partida(text,text) from public;
revoke all on function public.surf_kingo_finalizar_partida(text,text,uuid,jsonb,text) from public;
revoke all on function public.surf_kingo_admin_estado(text) from public;
revoke all on function public.surf_kingo_admin_guardar_config(text,jsonb) from public;
revoke all on function public.surf_kingo_admin_cerrar_dia(text,date) from public;

grant execute on function public.surf_kingo_usuario(text,text) to anon,authenticated;
grant execute on function public.surf_kingo_iniciar_partida(text,text) to anon,authenticated;
grant execute on function public.surf_kingo_finalizar_partida(text,text,uuid,jsonb,text) to anon,authenticated;
grant execute on function public.surf_kingo_admin_estado(text) to anon,authenticated;
grant execute on function public.surf_kingo_admin_guardar_config(text,jsonb) to anon,authenticated;
grant execute on function public.surf_kingo_admin_cerrar_dia(text,date) to anon,authenticated;
 or coalesce(item.value->>'points','') !~ '^[0-9]+
    raise exception 'Hay rangos de puntuación o puntos fuera de los límites permitidos';
  end if;
  if jsonb_typeof(v_podium)<>'array' or jsonb_array_length(v_podium)<>3
    or exists(select 1 from jsonb_array_elements_text(v_podium) x where x !~ '^[0-9]{1,5}$' or x::integer>10000) then
    raise exception 'Configura exactamente tres premios de podio entre 0 y 10000 puntos';
  end if;
  update public.surf_kingo_config set
    activo=coalesce((p_config->>'activo')::boolean,true),
    duracion_segundos=v_duration,
    limite_partidas_diarias=v_sessions,
    limite_puntos_diarios=v_points,
    recompensas=v_rewards,
    premios_podio=v_podium,
    actualizado_en=now()
  where id=true;
  return public.surf_kingo_admin_estado(p_admin);
end;
$function$;

create or replace function public.surf_kingo_admin_cerrar_dia(p_admin text,p_fecha date)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare
  v_cfg public.surf_kingo_config%rowtype;
  v_row record;
  v_position integer:=0;
  v_base_points integer;
  v_daily integer;
  v_award integer;
  v_month text:=to_char(p_fecha,'YYYY-MM');
  v_today date:=(now() at time zone 'America/Bogota')::date;
  v_awarded jsonb:='[]'::jsonb;
begin
  perform public._admin(p_admin);
  if p_fecha is null or p_fecha>=v_today then raise exception 'Solo puedes cerrar podios de días anteriores'; end if;
  perform pg_advisory_xact_lock(hashtext('surf-kingo-podium:'||p_fecha::text));
  if exists(select 1 from public.surf_kingo_podios_cerrados where fecha=p_fecha) then
    raise exception 'El podio de esa fecha ya fue cerrado';
  end if;
  select * into v_cfg from public.surf_kingo_config where id=true;
  insert into public.surf_kingo_podios_cerrados(fecha) values(p_fecha);
  for v_row in
    select u.cedula,u.nombre,max(s.puntaje) as puntaje
    from public.surf_kingo_sesiones s join public.usuarios u on u.cedula=s.cedula
    where s.fecha_local=p_fecha and s.estado='finalizada'
    group by u.cedula,u.nombre
    order by max(s.puntaje) desc,u.nombre
    limit 3
  loop
    v_position:=v_position+1;
    v_base_points:=coalesce((v_cfg.premios_podio->>(v_position-1))::integer,0);
    select coalesce(sum(puntos),0)::integer into v_daily from public.surf_kingo_recompensas
      where cedula=v_row.cedula and (creada_en at time zone 'America/Bogota')::date=v_today;
    v_award:=least(v_base_points,greatest(0,v_cfg.limite_puntos_diarios-v_daily));
    insert into public.surf_kingo_recompensas(cedula,tipo,posicion,fecha_podio,mes,puntos)
      values(v_row.cedula,'podio',v_position,p_fecha,v_month,v_award);
    v_awarded:=v_awarded||jsonb_build_array(jsonb_build_object(
      'position',v_position,'cedula',v_row.cedula,'name',v_row.nombre,'score',v_row.puntaje,'points',v_award
    ));
  end loop;
  return jsonb_build_object('date',p_fecha,'awarded',v_awarded);
end;
$function$;

-- El ranking y Mi panel ya consumen esta función: sumar aquí integra Surf sin duplicar el ranking.
create or replace function public._puntos_juegos_mes(p_ced text,p_mes text)
returns bigint
language sql
stable
set search_path to 'public'
as $function$
  select
    coalesce((
      select sum(sr.puntos)::bigint
      from public.sala_juegos_recompensas sr
      where sr.cedula=p_ced and sr.mes=p_mes
        and not exists (
          select 1 from public.rompecabezas_completados rc
          where rc.partida_id=sr.partida_id
        )
    ),0)
    +
    coalesce((
      select sum(rc.puntos+rc.legacy_extra_puntos)::bigint
      from public.rompecabezas_completados rc
      where rc.cedula=p_ced
        and to_char(rc.completado_en at time zone 'America/Bogota','YYYY-MM')=p_mes
    ),0)
    +
    coalesce((
      select sum(sk.puntos)::bigint
      from public.surf_kingo_recompensas sk
      where sk.cedula=p_ced and sk.mes=p_mes
    ),0);
$function$;

revoke all on function public.surf_kingo_usuario(text,text) from public;
revoke all on function public.surf_kingo_iniciar_partida(text,text) from public;
revoke all on function public.surf_kingo_finalizar_partida(text,text,uuid,jsonb,text) from public;
revoke all on function public.surf_kingo_admin_estado(text) from public;
revoke all on function public.surf_kingo_admin_guardar_config(text,jsonb) from public;
revoke all on function public.surf_kingo_admin_cerrar_dia(text,date) from public;

grant execute on function public.surf_kingo_usuario(text,text) to anon,authenticated;
grant execute on function public.surf_kingo_iniciar_partida(text,text) to anon,authenticated;
grant execute on function public.surf_kingo_finalizar_partida(text,text,uuid,jsonb,text) to anon,authenticated;
grant execute on function public.surf_kingo_admin_estado(text) to anon,authenticated;
grant execute on function public.surf_kingo_admin_guardar_config(text,jsonb) to anon,authenticated;
grant execute on function public.surf_kingo_admin_cerrar_dia(text,date) to anon,authenticated;

      or (item.value->>'min')::integer<1 or (item.value->>'min')::integer>100000
      or (item.value->>'points')::integer<0 or (item.value->>'points')::integer>1000) then
    raise exception 'Hay rangos de puntuación o puntos fuera de los límites permitidos';
  end if;
  if jsonb_typeof(v_podium)<>'array' or jsonb_array_length(v_podium)<>3
    or exists(select 1 from jsonb_array_elements_text(v_podium) x where x !~ '^[0-9]{1,5}$' or x::integer>10000) then
    raise exception 'Configura exactamente tres premios de podio entre 0 y 10000 puntos';
  end if;
  update public.surf_kingo_config set
    activo=coalesce((p_config->>'activo')::boolean,true),
    duracion_segundos=v_duration,
    limite_partidas_diarias=v_sessions,
    limite_puntos_diarios=v_points,
    recompensas=v_rewards,
    premios_podio=v_podium,
    actualizado_en=now()
  where id=true;
  return public.surf_kingo_admin_estado(p_admin);
end;
$function$;

create or replace function public.surf_kingo_admin_cerrar_dia(p_admin text,p_fecha date)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare
  v_cfg public.surf_kingo_config%rowtype;
  v_row record;
  v_position integer:=0;
  v_base_points integer;
  v_daily integer;
  v_award integer;
  v_month text:=to_char(p_fecha,'YYYY-MM');
  v_today date:=(now() at time zone 'America/Bogota')::date;
  v_awarded jsonb:='[]'::jsonb;
begin
  perform public._admin(p_admin);
  if p_fecha is null or p_fecha>=v_today then raise exception 'Solo puedes cerrar podios de días anteriores'; end if;
  perform pg_advisory_xact_lock(hashtext('surf-kingo-podium:'||p_fecha::text));
  if exists(select 1 from public.surf_kingo_podios_cerrados where fecha=p_fecha) then
    raise exception 'El podio de esa fecha ya fue cerrado';
  end if;
  select * into v_cfg from public.surf_kingo_config where id=true;
  insert into public.surf_kingo_podios_cerrados(fecha) values(p_fecha);
  for v_row in
    select u.cedula,u.nombre,max(s.puntaje) as puntaje
    from public.surf_kingo_sesiones s join public.usuarios u on u.cedula=s.cedula
    where s.fecha_local=p_fecha and s.estado='finalizada'
    group by u.cedula,u.nombre
    order by max(s.puntaje) desc,u.nombre
    limit 3
  loop
    v_position:=v_position+1;
    v_base_points:=coalesce((v_cfg.premios_podio->>(v_position-1))::integer,0);
    select coalesce(sum(puntos),0)::integer into v_daily from public.surf_kingo_recompensas
      where cedula=v_row.cedula and (creada_en at time zone 'America/Bogota')::date=v_today;
    v_award:=least(v_base_points,greatest(0,v_cfg.limite_puntos_diarios-v_daily));
    insert into public.surf_kingo_recompensas(cedula,tipo,posicion,fecha_podio,mes,puntos)
      values(v_row.cedula,'podio',v_position,p_fecha,v_month,v_award);
    v_awarded:=v_awarded||jsonb_build_array(jsonb_build_object(
      'position',v_position,'cedula',v_row.cedula,'name',v_row.nombre,'score',v_row.puntaje,'points',v_award
    ));
  end loop;
  return jsonb_build_object('date',p_fecha,'awarded',v_awarded);
end;
$function$;

-- El ranking y Mi panel ya consumen esta función: sumar aquí integra Surf sin duplicar el ranking.
create or replace function public._puntos_juegos_mes(p_ced text,p_mes text)
returns bigint
language sql
stable
set search_path to 'public'
as $function$
  select
    coalesce((
      select sum(sr.puntos)::bigint
      from public.sala_juegos_recompensas sr
      where sr.cedula=p_ced and sr.mes=p_mes
        and not exists (
          select 1 from public.rompecabezas_completados rc
          where rc.partida_id=sr.partida_id
        )
    ),0)
    +
    coalesce((
      select sum(rc.puntos+rc.legacy_extra_puntos)::bigint
      from public.rompecabezas_completados rc
      where rc.cedula=p_ced
        and to_char(rc.completado_en at time zone 'America/Bogota','YYYY-MM')=p_mes
    ),0)
    +
    coalesce((
      select sum(sk.puntos)::bigint
      from public.surf_kingo_recompensas sk
      where sk.cedula=p_ced and sk.mes=p_mes
    ),0);
$function$;

revoke all on function public.surf_kingo_usuario(text,text) from public;
revoke all on function public.surf_kingo_iniciar_partida(text,text) from public;
revoke all on function public.surf_kingo_finalizar_partida(text,text,uuid,jsonb,text) from public;
revoke all on function public.surf_kingo_admin_estado(text) from public;
revoke all on function public.surf_kingo_admin_guardar_config(text,jsonb) from public;
revoke all on function public.surf_kingo_admin_cerrar_dia(text,date) from public;

grant execute on function public.surf_kingo_usuario(text,text) to anon,authenticated;
grant execute on function public.surf_kingo_iniciar_partida(text,text) to anon,authenticated;
grant execute on function public.surf_kingo_finalizar_partida(text,text,uuid,jsonb,text) to anon,authenticated;
grant execute on function public.surf_kingo_admin_estado(text) to anon,authenticated;
grant execute on function public.surf_kingo_admin_guardar_config(text,jsonb) to anon,authenticated;
grant execute on function public.surf_kingo_admin_cerrar_dia(text,date) to anon,authenticated;
 or item.value::integer>10000) then
    raise exception 'Configura exactamente tres premios de podio entre 0 y 10000 puntos';
  end if;
  update public.surf_kingo_config set
    activo=coalesce((p_config->>'activo')::boolean,true),
    duracion_segundos=v_duration,
    limite_partidas_diarias=v_sessions,
    limite_puntos_diarios=v_points,
    recompensas=v_rewards,
    premios_podio=v_podium,
    actualizado_en=now()
  where id=true;
  return public.surf_kingo_admin_estado(p_admin);
end;
$function$;

create or replace function public.surf_kingo_admin_cerrar_dia(p_admin text,p_fecha date)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare
  v_cfg public.surf_kingo_config%rowtype;
  v_row record;
  v_position integer:=0;
  v_base_points integer;
  v_daily integer;
  v_award integer;
  v_month text:=to_char(p_fecha,'YYYY-MM');
  v_today date:=(now() at time zone 'America/Bogota')::date;
  v_awarded jsonb:='[]'::jsonb;
begin
  perform public._admin(p_admin);
  if p_fecha is null or p_fecha>=v_today then raise exception 'Solo puedes cerrar podios de días anteriores'; end if;
  perform pg_advisory_xact_lock(hashtext('surf-kingo-podium:'||p_fecha::text));
  if exists(select 1 from public.surf_kingo_podios_cerrados where fecha=p_fecha) then
    raise exception 'El podio de esa fecha ya fue cerrado';
  end if;
  select * into v_cfg from public.surf_kingo_config where id=true;
  insert into public.surf_kingo_podios_cerrados(fecha) values(p_fecha);
  for v_row in
    select u.cedula,u.nombre,max(s.puntaje) as puntaje
    from public.surf_kingo_sesiones s join public.usuarios u on u.cedula=s.cedula
    where s.fecha_local=p_fecha and s.estado='finalizada'
    group by u.cedula,u.nombre
    order by max(s.puntaje) desc,u.nombre
    limit 3
  loop
    v_position:=v_position+1;
    v_base_points:=coalesce((v_cfg.premios_podio->>(v_position-1))::integer,0);
    select coalesce(sum(puntos),0)::integer into v_daily from public.surf_kingo_recompensas
      where cedula=v_row.cedula and (creada_en at time zone 'America/Bogota')::date=v_today;
    v_award:=least(v_base_points,greatest(0,v_cfg.limite_puntos_diarios-v_daily));
    insert into public.surf_kingo_recompensas(cedula,tipo,posicion,fecha_podio,mes,puntos)
      values(v_row.cedula,'podio',v_position,p_fecha,v_month,v_award);
    v_awarded:=v_awarded||jsonb_build_array(jsonb_build_object(
      'position',v_position,'cedula',v_row.cedula,'name',v_row.nombre,'score',v_row.puntaje,'points',v_award
    ));
  end loop;
  return jsonb_build_object('date',p_fecha,'awarded',v_awarded);
end;
$function$;

-- El ranking y Mi panel ya consumen esta función: sumar aquí integra Surf sin duplicar el ranking.
create or replace function public._puntos_juegos_mes(p_ced text,p_mes text)
returns bigint
language sql
stable
set search_path to 'public'
as $function$
  select
    coalesce((
      select sum(sr.puntos)::bigint
      from public.sala_juegos_recompensas sr
      where sr.cedula=p_ced and sr.mes=p_mes
        and not exists (
          select 1 from public.rompecabezas_completados rc
          where rc.partida_id=sr.partida_id
        )
    ),0)
    +
    coalesce((
      select sum(rc.puntos+rc.legacy_extra_puntos)::bigint
      from public.rompecabezas_completados rc
      where rc.cedula=p_ced
        and to_char(rc.completado_en at time zone 'America/Bogota','YYYY-MM')=p_mes
    ),0)
    +
    coalesce((
      select sum(sk.puntos)::bigint
      from public.surf_kingo_recompensas sk
      where sk.cedula=p_ced and sk.mes=p_mes
    ),0);
$function$;

revoke all on function public.surf_kingo_usuario(text,text) from public;
revoke all on function public.surf_kingo_iniciar_partida(text,text) from public;
revoke all on function public.surf_kingo_finalizar_partida(text,text,uuid,jsonb,text) from public;
revoke all on function public.surf_kingo_admin_estado(text) from public;
revoke all on function public.surf_kingo_admin_guardar_config(text,jsonb) from public;
revoke all on function public.surf_kingo_admin_cerrar_dia(text,date) from public;

grant execute on function public.surf_kingo_usuario(text,text) to anon,authenticated;
grant execute on function public.surf_kingo_iniciar_partida(text,text) to anon,authenticated;
grant execute on function public.surf_kingo_finalizar_partida(text,text,uuid,jsonb,text) to anon,authenticated;
grant execute on function public.surf_kingo_admin_estado(text) to anon,authenticated;
grant execute on function public.surf_kingo_admin_guardar_config(text,jsonb) to anon,authenticated;
grant execute on function public.surf_kingo_admin_cerrar_dia(text,date) to anon,authenticated;
 or coalesce(item.value->>'points','') !~ '^[0-9]+
    raise exception 'Hay rangos de puntuación o puntos fuera de los límites permitidos';
  end if;
  if jsonb_typeof(v_podium)<>'array' or jsonb_array_length(v_podium)<>3
    or exists(select 1 from jsonb_array_elements_text(v_podium) x where x !~ '^[0-9]{1,5}$' or x::integer>10000) then
    raise exception 'Configura exactamente tres premios de podio entre 0 y 10000 puntos';
  end if;
  update public.surf_kingo_config set
    activo=coalesce((p_config->>'activo')::boolean,true),
    duracion_segundos=v_duration,
    limite_partidas_diarias=v_sessions,
    limite_puntos_diarios=v_points,
    recompensas=v_rewards,
    premios_podio=v_podium,
    actualizado_en=now()
  where id=true;
  return public.surf_kingo_admin_estado(p_admin);
end;
$function$;

create or replace function public.surf_kingo_admin_cerrar_dia(p_admin text,p_fecha date)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare
  v_cfg public.surf_kingo_config%rowtype;
  v_row record;
  v_position integer:=0;
  v_base_points integer;
  v_daily integer;
  v_award integer;
  v_month text:=to_char(p_fecha,'YYYY-MM');
  v_today date:=(now() at time zone 'America/Bogota')::date;
  v_awarded jsonb:='[]'::jsonb;
begin
  perform public._admin(p_admin);
  if p_fecha is null or p_fecha>=v_today then raise exception 'Solo puedes cerrar podios de días anteriores'; end if;
  perform pg_advisory_xact_lock(hashtext('surf-kingo-podium:'||p_fecha::text));
  if exists(select 1 from public.surf_kingo_podios_cerrados where fecha=p_fecha) then
    raise exception 'El podio de esa fecha ya fue cerrado';
  end if;
  select * into v_cfg from public.surf_kingo_config where id=true;
  insert into public.surf_kingo_podios_cerrados(fecha) values(p_fecha);
  for v_row in
    select u.cedula,u.nombre,max(s.puntaje) as puntaje
    from public.surf_kingo_sesiones s join public.usuarios u on u.cedula=s.cedula
    where s.fecha_local=p_fecha and s.estado='finalizada'
    group by u.cedula,u.nombre
    order by max(s.puntaje) desc,u.nombre
    limit 3
  loop
    v_position:=v_position+1;
    v_base_points:=coalesce((v_cfg.premios_podio->>(v_position-1))::integer,0);
    select coalesce(sum(puntos),0)::integer into v_daily from public.surf_kingo_recompensas
      where cedula=v_row.cedula and (creada_en at time zone 'America/Bogota')::date=v_today;
    v_award:=least(v_base_points,greatest(0,v_cfg.limite_puntos_diarios-v_daily));
    insert into public.surf_kingo_recompensas(cedula,tipo,posicion,fecha_podio,mes,puntos)
      values(v_row.cedula,'podio',v_position,p_fecha,v_month,v_award);
    v_awarded:=v_awarded||jsonb_build_array(jsonb_build_object(
      'position',v_position,'cedula',v_row.cedula,'name',v_row.nombre,'score',v_row.puntaje,'points',v_award
    ));
  end loop;
  return jsonb_build_object('date',p_fecha,'awarded',v_awarded);
end;
$function$;

-- El ranking y Mi panel ya consumen esta función: sumar aquí integra Surf sin duplicar el ranking.
create or replace function public._puntos_juegos_mes(p_ced text,p_mes text)
returns bigint
language sql
stable
set search_path to 'public'
as $function$
  select
    coalesce((
      select sum(sr.puntos)::bigint
      from public.sala_juegos_recompensas sr
      where sr.cedula=p_ced and sr.mes=p_mes
        and not exists (
          select 1 from public.rompecabezas_completados rc
          where rc.partida_id=sr.partida_id
        )
    ),0)
    +
    coalesce((
      select sum(rc.puntos+rc.legacy_extra_puntos)::bigint
      from public.rompecabezas_completados rc
      where rc.cedula=p_ced
        and to_char(rc.completado_en at time zone 'America/Bogota','YYYY-MM')=p_mes
    ),0)
    +
    coalesce((
      select sum(sk.puntos)::bigint
      from public.surf_kingo_recompensas sk
      where sk.cedula=p_ced and sk.mes=p_mes
    ),0);
$function$;

revoke all on function public.surf_kingo_usuario(text,text) from public;
revoke all on function public.surf_kingo_iniciar_partida(text,text) from public;
revoke all on function public.surf_kingo_finalizar_partida(text,text,uuid,jsonb,text) from public;
revoke all on function public.surf_kingo_admin_estado(text) from public;
revoke all on function public.surf_kingo_admin_guardar_config(text,jsonb) from public;
revoke all on function public.surf_kingo_admin_cerrar_dia(text,date) from public;

grant execute on function public.surf_kingo_usuario(text,text) to anon,authenticated;
grant execute on function public.surf_kingo_iniciar_partida(text,text) to anon,authenticated;
grant execute on function public.surf_kingo_finalizar_partida(text,text,uuid,jsonb,text) to anon,authenticated;
grant execute on function public.surf_kingo_admin_estado(text) to anon,authenticated;
grant execute on function public.surf_kingo_admin_guardar_config(text,jsonb) to anon,authenticated;
grant execute on function public.surf_kingo_admin_cerrar_dia(text,date) to anon,authenticated;

      or (item.value->>'min')::integer<1 or (item.value->>'min')::integer>100000
      or (item.value->>'points')::integer<0 or (item.value->>'points')::integer>1000) then
    raise exception 'Hay rangos de puntuación o puntos fuera de los límites permitidos';
  end if;
  if jsonb_typeof(v_podium)<>'array' or jsonb_array_length(v_podium)<>3
    or exists(select 1 from jsonb_array_elements_text(v_podium) x where x !~ '^[0-9]{1,5}$' or x::integer>10000) then
    raise exception 'Configura exactamente tres premios de podio entre 0 y 10000 puntos';
  end if;
  update public.surf_kingo_config set
    activo=coalesce((p_config->>'activo')::boolean,true),
    duracion_segundos=v_duration,
    limite_partidas_diarias=v_sessions,
    limite_puntos_diarios=v_points,
    recompensas=v_rewards,
    premios_podio=v_podium,
    actualizado_en=now()
  where id=true;
  return public.surf_kingo_admin_estado(p_admin);
end;
$function$;

create or replace function public.surf_kingo_admin_cerrar_dia(p_admin text,p_fecha date)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare
  v_cfg public.surf_kingo_config%rowtype;
  v_row record;
  v_position integer:=0;
  v_base_points integer;
  v_daily integer;
  v_award integer;
  v_month text:=to_char(p_fecha,'YYYY-MM');
  v_today date:=(now() at time zone 'America/Bogota')::date;
  v_awarded jsonb:='[]'::jsonb;
begin
  perform public._admin(p_admin);
  if p_fecha is null or p_fecha>=v_today then raise exception 'Solo puedes cerrar podios de días anteriores'; end if;
  perform pg_advisory_xact_lock(hashtext('surf-kingo-podium:'||p_fecha::text));
  if exists(select 1 from public.surf_kingo_podios_cerrados where fecha=p_fecha) then
    raise exception 'El podio de esa fecha ya fue cerrado';
  end if;
  select * into v_cfg from public.surf_kingo_config where id=true;
  insert into public.surf_kingo_podios_cerrados(fecha) values(p_fecha);
  for v_row in
    select u.cedula,u.nombre,max(s.puntaje) as puntaje
    from public.surf_kingo_sesiones s join public.usuarios u on u.cedula=s.cedula
    where s.fecha_local=p_fecha and s.estado='finalizada'
    group by u.cedula,u.nombre
    order by max(s.puntaje) desc,u.nombre
    limit 3
  loop
    v_position:=v_position+1;
    v_base_points:=coalesce((v_cfg.premios_podio->>(v_position-1))::integer,0);
    select coalesce(sum(puntos),0)::integer into v_daily from public.surf_kingo_recompensas
      where cedula=v_row.cedula and (creada_en at time zone 'America/Bogota')::date=v_today;
    v_award:=least(v_base_points,greatest(0,v_cfg.limite_puntos_diarios-v_daily));
    insert into public.surf_kingo_recompensas(cedula,tipo,posicion,fecha_podio,mes,puntos)
      values(v_row.cedula,'podio',v_position,p_fecha,v_month,v_award);
    v_awarded:=v_awarded||jsonb_build_array(jsonb_build_object(
      'position',v_position,'cedula',v_row.cedula,'name',v_row.nombre,'score',v_row.puntaje,'points',v_award
    ));
  end loop;
  return jsonb_build_object('date',p_fecha,'awarded',v_awarded);
end;
$function$;

-- El ranking y Mi panel ya consumen esta función: sumar aquí integra Surf sin duplicar el ranking.
create or replace function public._puntos_juegos_mes(p_ced text,p_mes text)
returns bigint
language sql
stable
set search_path to 'public'
as $function$
  select
    coalesce((
      select sum(sr.puntos)::bigint
      from public.sala_juegos_recompensas sr
      where sr.cedula=p_ced and sr.mes=p_mes
        and not exists (
          select 1 from public.rompecabezas_completados rc
          where rc.partida_id=sr.partida_id
        )
    ),0)
    +
    coalesce((
      select sum(rc.puntos+rc.legacy_extra_puntos)::bigint
      from public.rompecabezas_completados rc
      where rc.cedula=p_ced
        and to_char(rc.completado_en at time zone 'America/Bogota','YYYY-MM')=p_mes
    ),0)
    +
    coalesce((
      select sum(sk.puntos)::bigint
      from public.surf_kingo_recompensas sk
      where sk.cedula=p_ced and sk.mes=p_mes
    ),0);
$function$;

revoke all on function public.surf_kingo_usuario(text,text) from public;
revoke all on function public.surf_kingo_iniciar_partida(text,text) from public;
revoke all on function public.surf_kingo_finalizar_partida(text,text,uuid,jsonb,text) from public;
revoke all on function public.surf_kingo_admin_estado(text) from public;
revoke all on function public.surf_kingo_admin_guardar_config(text,jsonb) from public;
revoke all on function public.surf_kingo_admin_cerrar_dia(text,date) from public;

grant execute on function public.surf_kingo_usuario(text,text) to anon,authenticated;
grant execute on function public.surf_kingo_iniciar_partida(text,text) to anon,authenticated;
grant execute on function public.surf_kingo_finalizar_partida(text,text,uuid,jsonb,text) to anon,authenticated;
grant execute on function public.surf_kingo_admin_estado(text) to anon,authenticated;
grant execute on function public.surf_kingo_admin_guardar_config(text,jsonb) to anon,authenticated;
grant execute on function public.surf_kingo_admin_cerrar_dia(text,date) to anon,authenticated;
