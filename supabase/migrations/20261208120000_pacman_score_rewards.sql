-- Recompensa de Pac-Man por alcanzar una meta de puntuación.
create table if not exists public.pacman_recompensas (
  cedula text primary key references public.usuarios(cedula) on delete cascade,
  puntaje_alcanzado integer not null check (puntaje_alcanzado >= 0),
  meta_puntaje integer not null check (meta_puntaje >= 1),
  puntos_otorgados integer not null check (puntos_otorgados >= 0),
  creada_en timestamptz not null default now()
);
alter table public.pacman_recompensas enable row level security;
revoke all on public.pacman_recompensas from anon, authenticated;

create or replace function public.pacman_admin_recompensa_guardar(
  p_admin text, p_meta integer, p_puntos integer
) returns void
language plpgsql security definer set search_path to public,extensions
as $function$
begin
  perform public._admin(p_admin);
  if p_meta is null or p_meta < 1 or p_meta > 1000000 then raise exception 'La meta debe estar entre 1 y 1.000.000 puntos'; end if;
  if p_puntos is null or p_puntos < 0 or p_puntos > 100000 then raise exception 'La recompensa debe estar entre 0 y 100.000 puntos'; end if;
  insert into public.configuracion_ranking(clave,valor_int,actualizado) values ('pacman_meta_puntaje',p_meta,now())
  on conflict(clave) do update set valor_int=excluded.valor_int,actualizado=now();
  insert into public.configuracion_ranking(clave,valor_int,actualizado) values ('pacman_puntos_recompensa',p_puntos,now())
  on conflict(clave) do update set valor_int=excluded.valor_int,actualizado=now();
end;
$function$;

create or replace function public.pacman_recompensa_reclamar(p_ced text,p_clave text,p_puntaje integer)
returns jsonb language plpgsql security definer set search_path to public,extensions
as $function$
declare v_meta integer; v_puntos integer; v_nombre text; v_inserted text;
begin
  perform public._user(p_ced,p_clave);
  if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en la Sala de juegos'; end if;
  if p_puntaje is null or p_puntaje<0 or p_puntaje>10000000 then raise exception 'Puntaje de Pac-Man no válido'; end if;
  perform pg_advisory_xact_lock(hashtext('pacman-recompensa:'||p_ced));
  select coalesce((select valor_int from public.configuracion_ranking where clave='pacman_meta_puntaje'),1000),
         coalesce((select valor_int from public.configuracion_ranking where clave='pacman_puntos_recompensa'),100)
    into v_meta,v_puntos;
  if p_puntaje<v_meta then return jsonb_build_object('awarded',false,'below_target',true,'target_score',v_meta,'reward_points',v_puntos); end if;
  select nombre into v_nombre from public.usuarios where cedula=p_ced;
  insert into public.pacman_recompensas(cedula,puntaje_alcanzado,meta_puntaje,puntos_otorgados)
  values(p_ced,p_puntaje,v_meta,v_puntos) on conflict(cedula) do nothing returning cedula into v_inserted;
  if v_inserted is null then return jsonb_build_object('awarded',false,'already_awarded',true); end if;
  if v_puntos>0 then
    insert into public.ajustes_puntos_admin(cedula,categoria,puntos,motivo,mes,creado_por)
    values(p_ced,'sala_juegos',v_puntos,'Recompensa Pac-Man: meta de '||v_meta||' puntos de juego alcanzada',
      to_char(now() at time zone 'America/Bogota','YYYY-MM-'),'Pac-Man');
  end if;
  return jsonb_build_object('awarded',true,'points',v_puntos,'target_score',v_meta,'score',p_puntaje,'name',v_nombre);
end;
$function$;
revoke all on function public.pacman_admin_recompensa_guardar(text,integer,integer) from public;
revoke all on function public.pacman_recompensa_reclamar(text,text,integer) from public;
grant execute on function public.pacman_admin_recompensa_guardar(text,integer,integer) to anon,authenticated;
grant execute on function public.pacman_recompensa_reclamar(text,text,integer) to anon,authenticated;
notify pgrst,'reload schema';
