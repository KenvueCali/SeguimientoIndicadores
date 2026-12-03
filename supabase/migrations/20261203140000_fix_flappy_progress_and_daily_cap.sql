-- Flappy Bird: permitir récords sin límite artificial y garantizar asociación al nivel.
-- La recompensa diaria permanece limitada a 100 puntos por usuario.

alter table public.sala_juegos_partidas
  drop constraint if exists sala_juegos_partidas_puntaje_check;
alter table public.sala_juegos_partidas
  add constraint sala_juegos_partidas_puntaje_check check (puntaje is null or puntaje >= 0);

alter table public.sala_juegos_records
  drop constraint if exists sala_juegos_records_mejor_puntaje_check;
alter table public.sala_juegos_records
  add constraint sala_juegos_records_mejor_puntaje_check check (mejor_puntaje >= 0);

alter table public.sala_juegos_records
  drop constraint if exists sala_juegos_records_ultimo_puntaje_check;
alter table public.sala_juegos_records
  add constraint sala_juegos_records_ultimo_puntaje_check check (ultimo_puntaje >= 0);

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
  -- El juego acelera y el intervalo de obstáculos puede llegar a 72 frames (1.2 segundos).
  -- 1 segundo por punto es una tolerancia conservadora para todos los niveles configurables.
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

  v_daily_after:=v_daily_before+v_reward;
  select * into v_record from public.sala_juegos_records where cedula=p_ced;
  return jsonb_build_object(
    'score',p_puntaje,'previous_score',v_previous_score,'record',v_record.mejor_puntaje,
    'new_record',v_new_best,'beat_previous',v_beat_previous,'points_earned',v_reward,
    'points_per_record',coalesce(v_points,2),'points_total',v_record.puntos_acumulados,
    'sessions',v_record.partidas,'first_session',v_record.partidas=1,
    'daily_points_earned',v_daily_after,
    'daily_points_remaining',greatest(0,v_daily_limit-v_daily_after),
    'daily_points_limit',v_daily_limit
  );
end;
$function$;

revoke all on function public.sala_juegos_finalizar_partida(text,text,uuid,integer) from public;
grant execute on function public.sala_juegos_finalizar_partida(text,text,uuid,integer) to anon,authenticated;
notify pgrst,'reload schema';
