-- Bono único de 500 puntos al completar todos los niveles activos de todos los mundos activos.
create table if not exists public.sala_juegos_bonos_finalizacion (
  cedula text primary key references public.usuarios(cedula) on delete cascade,
  partida_id uuid not null unique references public.sala_juegos_partidas(id) on delete cascade,
  puntos integer not null default 500 check (puntos = 500),
  otorgado_en timestamptz not null default now()
);
alter table public.sala_juegos_bonos_finalizacion enable row level security;
revoke all on public.sala_juegos_bonos_finalizacion from public, anon, authenticated;

create or replace function public._sala_juegos_registrar_nivel_completado()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_world uuid;
  v_next uuid;
  v_bonus_cedula text;
begin
  if new.finalizada_en is null or new.puntaje is null or new.nivel_id is null or new.es_repeticion then
    return new;
  end if;

  select e.mundo_id into v_world
  from public.sala_juegos_etapas e
  join public.sala_juegos_mundos m on m.id=e.mundo_id
  where e.id=new.nivel_id and e.activa and m.activa
    and new.puntaje>=e.puntaje_objetivo;
  if v_world is null then return new; end if;

  insert into public.sala_juegos_progreso_niveles(cedula,nivel_id,mejor_puntaje,partida_id)
  values(new.cedula,new.nivel_id,new.puntaje,new.id)
  on conflict(cedula,nivel_id) do update
    set mejor_puntaje=greatest(public.sala_juegos_progreso_niveles.mejor_puntaje,excluded.mejor_puntaje);

  if not exists(
    select 1 from public.sala_juegos_etapas e
    where e.mundo_id=v_world and e.activa
      and not exists(
        select 1 from public.sala_juegos_progreso_niveles p
        where p.cedula=new.cedula and p.nivel_id=e.id
      )
  ) then
    insert into public.sala_juegos_progreso_mundos(cedula,mundo_id,completado_en)
    values(new.cedula,v_world,now())
    on conflict(cedula,mundo_id) do update
      set completado_en=coalesce(public.sala_juegos_progreso_mundos.completado_en,excluded.completado_en);

    select m.id into v_next
    from public.sala_juegos_mundos m
    where m.activa and m.orden>(select orden from public.sala_juegos_mundos where id=v_world)
    order by m.orden limit 1;

    if v_next is not null then
      insert into public.sala_juegos_progreso_mundos(cedula,mundo_id)
      values(new.cedula,v_next) on conflict(cedula,mundo_id) do nothing;
    end if;
  end if;

  -- El bono solo se entrega cuando existe al menos un nivel activo y todos
  -- los niveles activos de todos los mundos activos figuran como completados.
  if exists(
    select 1 from public.sala_juegos_etapas e
    join public.sala_juegos_mundos m on m.id=e.mundo_id
    where e.activa and m.activa
  ) and not exists(
    select 1 from public.sala_juegos_etapas e
    join public.sala_juegos_mundos m on m.id=e.mundo_id
    where e.activa and m.activa
      and not exists(
        select 1 from public.sala_juegos_progreso_niveles p
        where p.cedula=new.cedula and p.nivel_id=e.id
      )
  ) then
    insert into public.sala_juegos_bonos_finalizacion(cedula,partida_id,puntos)
    values(new.cedula,new.id,500)
    on conflict(cedula) do nothing
    returning cedula into v_bonus_cedula;

    if v_bonus_cedula is not null then
      update public.sala_juegos_records
      set puntos_acumulados=coalesce(puntos_acumulados,0)+500,
          actualizado_en=now()
      where cedula=new.cedula;

      update public.sala_juegos_partidas
      set puntos_otorgados=coalesce(puntos_otorgados,0)+500
      where id=new.id;
    end if;
  end if;

  return new;
end;
$function$;

create or replace function public.sala_juegos_finalizar_partida(
  p_ced text,p_clave text,p_sesion uuid,p_puntaje integer
) returns jsonb
language plpgsql security definer set search_path to public,extensions
as $function$
declare
  v_game public.sala_juegos_partidas%rowtype;
  v_record public.sala_juegos_records%rowtype;
  v_points integer;
  v_reward integer := 0;
  v_completion_bonus integer := 0;
  v_daily_before integer := 0;
  v_daily_after integer := 0;
  v_daily_limit constant integer := 100;
  v_beat_previous boolean := false;
  v_new_best boolean := false;
  v_previous_score integer := 0;
  v_elapsed numeric;
  v_month text := to_char(now() at time zone 'America/Bogota','YYYY-MM');
begin
  perform public._user(p_ced,p_clave);
  if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then
    raise exception 'El perfil creador no participa en la Sala de juegos';
  end if;
  if p_puntaje is null or p_puntaje<0 then raise exception 'Puntaje no válido'; end if;

  perform pg_advisory_xact_lock(hashtext(p_ced));
  select * into v_game from public.sala_juegos_partidas
  where id=p_sesion and cedula=p_ced and finalizada_en is null for update;
  if v_game.id is null then raise exception 'La partida no existe o ya fue cerrada'; end if;

  v_elapsed := extract(epoch from (clock_timestamp()-v_game.iniciada_en));
  if v_elapsed < 2 then raise exception 'La partida terminó demasiado rápido'; end if;
  if p_puntaje > greatest(0,floor((v_elapsed-1.1)/1.0)) then
    raise exception 'El puntaje no corresponde con la duración de la partida';
  end if;

  select coalesce(valor_int,2) into v_points
  from public.configuracion_ranking where clave='puntos_nuevo_record_flappy';
  select * into v_record from public.sala_juegos_records where cedula=p_ced for update;

  select coalesce(sum(puntos),0)::integer into v_daily_before
  from public.sala_juegos_recompensas
  where cedula=p_ced
    and (creada_en at time zone 'America/Bogota')::date=(now() at time zone 'America/Bogota')::date;

  if v_game.es_repeticion then
    update public.sala_juegos_partidas
    set finalizada_en=now(),puntaje=p_puntaje,puntos_otorgados=0
    where id=p_sesion;

    v_daily_after:=v_daily_before;
    return jsonb_build_object(
      'score',p_puntaje,
      'previous_score',coalesce(v_record.ultimo_puntaje,0),
      'record',coalesce(v_record.mejor_puntaje,0),
      'new_record',false,
      'beat_previous',false,
      'points_earned',0,
      'completion_bonus',0,
      'points_per_record',coalesce(v_points,2),
      'points_total',coalesce(v_record.puntos_acumulados,0),
      'sessions',coalesce(v_record.partidas,0),
      'first_session',false,
      'daily_points_earned',v_daily_after,
      'daily_points_remaining',greatest(0,v_daily_limit-v_daily_after),
      'daily_points_limit',v_daily_limit,
      'replay',true
    );
  end if;

  if v_record.cedula is null then
    insert into public.sala_juegos_records(cedula,mejor_puntaje,ultimo_puntaje,partidas,actualizado_en,mejorado_en)
    values(p_ced,p_puntaje,p_puntaje,1,now(),now());
  else
    v_previous_score := v_record.ultimo_puntaje;
    v_beat_previous := p_puntaje > v_previous_score;
    v_new_best := p_puntaje > v_record.mejor_puntaje;
    if v_beat_previous then
      v_reward := least(coalesce(v_points,2),greatest(0,v_daily_limit-v_daily_before));
    end if;
    update public.sala_juegos_records set
      mejor_puntaje=greatest(mejor_puntaje,p_puntaje),
      ultimo_puntaje=p_puntaje,
      partidas=partidas+1,
      puntos_acumulados=puntos_acumulados+v_reward,
      actualizado_en=now(),
      mejorado_en=case when v_new_best then now() else mejorado_en end
    where cedula=p_ced;
  end if;

  update public.sala_juegos_partidas
  set finalizada_en=now(),puntaje=p_puntaje,puntos_otorgados=v_reward
  where id=p_sesion;

  if v_reward>0 then
    insert into public.sala_juegos_recompensas(cedula,partida_id,mes,puntos)
    values(p_ced,p_sesion,v_month,v_reward);
  end if;

  select coalesce(b.puntos,0) into v_completion_bonus
  from public.sala_juegos_bonos_finalizacion b
  where b.partida_id=p_sesion;
  v_completion_bonus:=coalesce(v_completion_bonus,0);

  v_daily_after:=v_daily_before+v_reward;
  select * into v_record from public.sala_juegos_records where cedula=p_ced;
  return jsonb_build_object(
    'score',p_puntaje,
    'previous_score',v_previous_score,
    'record',v_record.mejor_puntaje,
    'new_record',v_new_best,
    'beat_previous',v_beat_previous,
    'points_earned',v_reward+v_completion_bonus,
    'completion_bonus',v_completion_bonus,
    'points_per_record',coalesce(v_points,2),
    'points_total',v_record.puntos_acumulados,
    'sessions',v_record.partidas,
    'first_session',v_record.partidas=1,
    'daily_points_earned',v_daily_after,
    'daily_points_remaining',greatest(0,v_daily_limit-v_daily_after),
    'daily_points_limit',v_daily_limit,
    'replay',false
  );
end;
$function$;

revoke all on function public._sala_juegos_registrar_nivel_completado() from public,anon,authenticated;
revoke all on function public.sala_juegos_finalizar_partida(text,text,uuid,integer) from public;
grant execute on function public.sala_juegos_finalizar_partida(text,text,uuid,integer) to anon,authenticated;
notify pgrst,'reload schema';
