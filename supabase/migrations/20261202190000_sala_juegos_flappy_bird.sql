-- Sala de juegos: Flappy Bird, récords personales y catálogo de aves administrado
create table if not exists public.sala_juegos_records (
  cedula text primary key references public.usuarios(cedula) on delete cascade,
  mejor_puntaje integer not null default 0 check (mejor_puntaje between 0 and 500),
  ultimo_puntaje integer not null default 0 check (ultimo_puntaje between 0 and 500),
  partidas integer not null default 0,
  puntos_acumulados integer not null default 0,
  actualizado_en timestamptz not null default now(),
  mejorado_en timestamptz
);

create table if not exists public.sala_juegos_partidas (
  id uuid primary key default gen_random_uuid(),
  cedula text not null references public.usuarios(cedula) on delete cascade,
  iniciada_en timestamptz not null default now(),
  finalizada_en timestamptz,
  puntaje integer check (puntaje between 0 and 500),
  puntos_otorgados integer not null default 0
);

create index if not exists sala_juegos_partidas_cedula_fecha_idx
  on public.sala_juegos_partidas(cedula, iniciada_en desc);

create table if not exists public.sala_juegos_recompensas (
  id bigint generated always as identity primary key,
  cedula text not null references public.usuarios(cedula) on delete cascade,
  partida_id uuid not null unique references public.sala_juegos_partidas(id) on delete cascade,
  mes text not null,
  puntos integer not null check (puntos >= 0),
  creada_en timestamptz not null default now()
);
create index if not exists sala_juegos_recompensas_cedula_mes_idx
  on public.sala_juegos_recompensas(cedula, mes);

create table if not exists public.sala_juegos_aves (
  id uuid primary key default gen_random_uuid(),
  nombre text not null check (length(trim(nombre)) between 2 and 40),
  imagen_data text not null,
  activa boolean not null default true,
  creada_en timestamptz not null default now(),
  actualizada_en timestamptz not null default now(),
  constraint sala_juegos_aves_imagen_size check (length(imagen_data) <= 500000),
  constraint sala_juegos_aves_imagen_type check (imagen_data ~ '^data:image/(webp|png|jpeg);base64,')
);

alter table public.sala_juegos_records enable row level security;
alter table public.sala_juegos_partidas enable row level security;
alter table public.sala_juegos_recompensas enable row level security;
alter table public.sala_juegos_aves enable row level security;

revoke all on public.sala_juegos_records, public.sala_juegos_partidas, public.sala_juegos_recompensas, public.sala_juegos_aves from anon, authenticated;
revoke all on sequence public.sala_juegos_recompensas_id_seq from anon, authenticated;

insert into public.configuracion_ranking(clave, valor_int, actualizado)
values ('puntos_nuevo_record_flappy', 2, now())
on conflict (clave) do nothing;

create or replace function public._ranking(p_mes text)
returns table(cedula text, nombre text, puntos bigint)
language sql
security definer
set search_path to public
as $function$
  select u.cedula, u.nombre,
    coalesce((select sum(i.puntos) from public.registros r
      join public.indicadores i on i.id=r.indicador_id
      where r.cedula=u.cedula and r.cumplido and to_char(r.fecha,'YYYY-MM')=p_mes),0)
    + coalesce((select sum(p.puntos) from public.postulaciones p
      where p.cedula=u.cedula and p.estado='aprobada' and p.mes=p_mes),0)
    + coalesce((select sum(mi.puntos) from public.misiones_completadas mc
      join public.misiones mi on mi.id=mc.mision_id
      where mc.cedula=u.cedula and mc.estado='aprobada'
        and to_char(mc.validada_en at time zone 'America/Bogota','YYYY-MM')=p_mes),0)
    + coalesce((select sum(sr.puntos) from public.sala_juegos_recompensas sr
      where sr.cedula=u.cedula and sr.mes=p_mes),0)
  from public.usuarios u
  where u.rol <> 'creador';
$function$;

create or replace function public.sala_juegos_usuario(p_ced text, p_clave text)
returns jsonb
language plpgsql
security definer
set search_path to public, extensions
as $function$
declare v_user public.usuarios%rowtype; v_record public.sala_juegos_records%rowtype;
  v_points integer; v_month text := to_char(now() at time zone 'America/Bogota','YYYY-MM');
begin
  perform public._user(p_ced,p_clave);
  select * into v_user from public.usuarios where cedula=p_ced;
  if v_user.rol='creador' then raise exception 'El perfil creador no participa en la Sala de juegos'; end if;
  select coalesce(valor_int,2) into v_points from public.configuracion_ranking where clave='puntos_nuevo_record_flappy';
  select * into v_record from public.sala_juegos_records where cedula=p_ced;
  return jsonb_build_object(
    'points_per_record',coalesce(v_points,2),
    'record',case when v_record.cedula is null then 0 else v_record.mejor_puntaje end,
    'last_score',case when v_record.cedula is null then 0 else v_record.ultimo_puntaje end,
    'sessions',case when v_record.cedula is null then 0 else v_record.partidas end,
    'points_total',case when v_record.cedula is null then 0 else v_record.puntos_acumulados end,
    'points_month',(select coalesce(sum(puntos),0) from public.sala_juegos_recompensas where cedula=p_ced and mes=v_month),
    'birds',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',nombre,'image',imagen_data) order by creada_en,id)
      from public.sala_juegos_aves where activa),'[]'::jsonb)
  );
end;
$function$;

create or replace function public.sala_juegos_iniciar_partida(p_ced text, p_clave text)
returns uuid
language plpgsql
security definer
set search_path to public, extensions
as $function$
declare v_id uuid;
begin
  perform public._user(p_ced,p_clave);
  if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then
    raise exception 'El perfil creador no participa en la Sala de juegos';
  end if;
  insert into public.sala_juegos_partidas(cedula) values(p_ced) returning id into v_id;
  return v_id;
end;
$function$;

create or replace function public.sala_juegos_finalizar_partida(p_ced text, p_clave text, p_sesion uuid, p_puntaje integer)
returns jsonb
language plpgsql
security definer
set search_path to public, extensions
as $function$
declare v_game public.sala_juegos_partidas%rowtype; v_record public.sala_juegos_records%rowtype;
  v_points integer; v_reward integer := 0; v_new boolean := false;
  v_month text := to_char(now() at time zone 'America/Bogota','YYYY-MM');
begin
  perform public._user(p_ced,p_clave);
  if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then
    raise exception 'El perfil creador no participa en la Sala de juegos';
  end if;
  if p_puntaje is null or p_puntaje<0 or p_puntaje>500 then raise exception 'Puntaje no válido'; end if;
  select * into v_game from public.sala_juegos_partidas
    where id=p_sesion and cedula=p_ced and finalizada_en is null for update;
  if v_game.id is null then raise exception 'La partida no existe o ya fue cerrada'; end if;
  if now()-v_game.iniciada_en < interval '2 seconds' then raise exception 'La partida terminó demasiado rápido'; end if;
  if p_puntaje > floor(extract(epoch from (now()-v_game.iniciada_en))/0.75)+2 then
    raise exception 'El puntaje no corresponde con la duración de la partida';
  end if;

  select coalesce(valor_int,2) into v_points from public.configuracion_ranking where clave='puntos_nuevo_record_flappy';
  select * into v_record from public.sala_juegos_records where cedula=p_ced for update;
  if v_record.cedula is null then
    insert into public.sala_juegos_records(cedula,mejor_puntaje,ultimo_puntaje,partidas,actualizado_en,mejorado_en)
    values(p_ced,p_puntaje,p_puntaje,1,now(),now());
    v_new := true;
  else
    v_new := p_puntaje > v_record.mejor_puntaje;
    if v_new then v_reward := coalesce(v_points,2); end if;
    update public.sala_juegos_records set
      mejor_puntaje=greatest(mejor_puntaje,p_puntaje),
      ultimo_puntaje=p_puntaje,
      partidas=partidas+1,
      puntos_acumulados=puntos_acumulados+v_reward,
      actualizado_en=now(),
      mejorado_en=case when v_new then now() else mejorado_en end
    where cedula=p_ced;
  end if;

  update public.sala_juegos_partidas set finalizada_en=now(),puntaje=p_puntaje,puntos_otorgados=v_reward where id=p_sesion;
  if v_reward>0 then
    insert into public.sala_juegos_recompensas(cedula,partida_id,mes,puntos)
    values(p_ced,p_sesion,v_month,v_reward);
  end if;
  select * into v_record from public.sala_juegos_records where cedula=p_ced;
  return jsonb_build_object(
    'score',p_puntaje,'previous_record',case when v_new and v_record.partidas=1 then 0 else v_record.mejor_puntaje end,
    'record',v_record.mejor_puntaje,'new_record',v_new,'points_earned',v_reward,
    'points_per_record',coalesce(v_points,2),'points_total',v_record.puntos_acumulados,
    'sessions',v_record.partidas,'first_session',v_record.partidas=1
  );
end;
$function$;

create or replace function public.sala_juegos_admin_estado(p_admin text)
returns jsonb
language plpgsql
security definer
set search_path to public, extensions
as $function$
declare v_points integer;
begin
  perform public._admin(p_admin);
  select coalesce(valor_int,2) into v_points from public.configuracion_ranking where clave='puntos_nuevo_record_flappy';
  return jsonb_build_object(
    'points_per_record',coalesce(v_points,2),
    'birds',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',nombre,'image',imagen_data,'active',activa) order by creada_en desc)
      from public.sala_juegos_aves),'[]'::jsonb),
    'records',coalesce((select jsonb_agg(jsonb_build_object('cedula',r.cedula,'nombre',u.nombre,'record',r.mejor_puntaje,'points',r.puntos_acumulados,'sessions',r.partidas) order by r.mejor_puntaje desc)
      from public.sala_juegos_records r join public.usuarios u using(cedula)),'[]'::jsonb)
  );
end;
$function$;

create or replace function public.sala_juegos_admin_set_puntos(p_admin text, p_puntos integer)
returns void
language plpgsql
security definer
set search_path to public, extensions
as $function$
begin
  perform public._admin(p_admin);
  if p_puntos is null or p_puntos<0 or p_puntos>1000 then raise exception 'Los puntos deben estar entre 0 y 1000'; end if;
  insert into public.configuracion_ranking(clave,valor_int,actualizado)
  values('puntos_nuevo_record_flappy',p_puntos,now())
  on conflict(clave) do update set valor_int=excluded.valor_int,actualizado=now();
end;
$function$;

create or replace function public.sala_juegos_admin_ave_guardar(p_admin text, p_id uuid, p_nombre text, p_imagen text, p_activa boolean default true)
returns uuid
language plpgsql
security definer
set search_path to public, extensions
as $function$
declare v_id uuid;
begin
  perform public._admin(p_admin);
  if length(trim(coalesce(p_nombre,'')))<2 or length(trim(p_nombre))>40 then raise exception 'El nombre debe tener entre 2 y 40 caracteres'; end if;
  if p_imagen is null or length(p_imagen)>500000 or p_imagen !~ '^data:image/(webp|png|jpeg);base64,' then
    raise exception 'Imagen no válida. Usa JPG, PNG o WebP de máximo 350 KB.';
  end if;
  if p_id is null then
    insert into public.sala_juegos_aves(nombre,imagen_data,activa)
    values(trim(p_nombre),p_imagen,coalesce(p_activa,true)) returning id into v_id;
  else
    update public.sala_juegos_aves set nombre=trim(p_nombre),imagen_data=p_imagen,
      activa=coalesce(p_activa,true),actualizada_en=now() where id=p_id returning id into v_id;
    if v_id is null then raise exception 'No se encontró el ave seleccionada'; end if;
  end if;
  return v_id;
end;
$function$;

create or replace function public.sala_juegos_admin_ave_eliminar(p_admin text, p_id uuid)
returns void
language plpgsql
security definer
set search_path to public, extensions
as $function$
begin
  perform public._admin(p_admin);
  delete from public.sala_juegos_aves where id=p_id;
end;
$function$;

revoke all on function public.sala_juegos_usuario(text,text) from public;
revoke all on function public.sala_juegos_iniciar_partida(text,text) from public;
revoke all on function public.sala_juegos_finalizar_partida(text,text,uuid,integer) from public;
revoke all on function public.sala_juegos_admin_estado(text) from public;
revoke all on function public.sala_juegos_admin_set_puntos(text,integer) from public;
revoke all on function public.sala_juegos_admin_ave_guardar(text,uuid,text,text,boolean) from public;
revoke all on function public.sala_juegos_admin_ave_eliminar(text,uuid) from public;

grant execute on function public.sala_juegos_usuario(text,text) to anon, authenticated;
grant execute on function public.sala_juegos_iniciar_partida(text,text) to anon, authenticated;
grant execute on function public.sala_juegos_finalizar_partida(text,text,uuid,integer) to anon, authenticated;
grant execute on function public.sala_juegos_admin_estado(text) to anon, authenticated;
grant execute on function public.sala_juegos_admin_set_puntos(text,integer) to anon, authenticated;
grant execute on function public.sala_juegos_admin_ave_guardar(text,uuid,text,text,boolean) to anon, authenticated;
grant execute on function public.sala_juegos_admin_ave_eliminar(text,uuid) to anon, authenticated;
