-- Flappy Bird: las repeticiones mejoran récord personal sin puntos ni progreso duplicado.
-- Los bonos de finalización se suman al ranking mensual consolidado.

create or replace function public._ranking(p_mes text)
returns table(cedula text,nombre text,puntos bigint)
language sql
security definer
set search_path to public
as $function$
 select u.cedula,u.nombre,
   coalesce((select sum(i.puntos) from public.registros r join public.indicadores i on i.id=r.indicador_id where r.cedula=u.cedula and r.cumplido and to_char(r.fecha,'YYYY-MM')=p_mes),0)
  +coalesce((select sum(p.puntos) from public.postulaciones p where p.cedula=u.cedula and p.estado='aprobada' and p.mes=p_mes),0)
  +coalesce((select sum(mi.puntos) from public.misiones_completadas mc join public.misiones mi on mi.id=mc.mision_id where mc.cedula=u.cedula and mc.estado='aprobada' and to_char(mc.validada_en at time zone 'America/Bogota','YYYY-MM')=p_mes),0)
  +coalesce((select sum(sr.puntos) from public.sala_juegos_recompensas sr where sr.cedula=u.cedula and sr.mes=p_mes),0)
  +coalesce((select sum(bf.puntos) from public.sala_juegos_bonos_finalizacion bf where bf.cedula=u.cedula and to_char(bf.otorgado_en at time zone 'America/Bogota','YYYY-MM')=p_mes),0)
  +coalesce((select sum(mr.puntos) from public.mecanografia_recompensas mr where mr.cedula=u.cedula and mr.mes=p_mes),0)
  +coalesce((select sum(ap.puntos) from public.ajustes_puntos_admin ap where ap.cedula=u.cedula and ap.mes=p_mes),0)
 from public.usuarios u where u.rol<>'creador';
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
 v_reward integer:=0;
 v_completion_bonus integer:=0;
 v_daily_before integer:=0;
 v_daily_after integer:=0;
 v_daily_limit constant integer:=100;
 v_beat_previous boolean:=false;
 v_new_best boolean:=false;
 v_previous_score integer:=0;
 v_elapsed numeric;
 v_month text:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
begin
 perform public._user(p_ced,p_clave);
 if p_puntaje is null or p_puntaje<0 then raise exception 'Puntaje no válido'; end if;
 perform pg_advisory_xact_lock(hashtext(p_ced));
 select * into v_game from public.sala_juegos_partidas
 where id=p_sesion and cedula=p_ced and finalizada_en is null for update;
 if v_game.id is null then raise exception 'La partida no existe o ya fue cerrada'; end if;
 v_elapsed:=extract(epoch from (clock_timestamp()-v_game.iniciada_en));
 if v_elapsed<2 then raise exception 'La partida terminó demasiado rápido'; end if;
 if p_puntaje>greatest(0,floor((v_elapsed-1.1)/1.0)) then
   raise exception 'El puntaje no corresponde con la duración de la partida';
 end if;
 select coalesce(valor_int,2) into v_points from public.configuracion_ranking where clave='puntos_nuevo_record_flappy';
 select * into v_record from public.sala_juegos_records where cedula=p_ced for update;
 select coalesce(sum(puntos),0)::integer into v_daily_before
 from public.sala_juegos_recompensas
 where cedula=p_ced and (creada_en at time zone 'America/Bogota')::date=(now() at time zone 'America/Bogota')::date;

 -- Una repetición no genera puntos ni altera niveles, pero sí puede mejorar el récord personal.
 if v_game.es_repeticion then
   v_previous_score:=coalesce(v_record.mejor_puntaje,0);
   v_new_best:=p_puntaje>v_previous_score;
   if v_record.cedula is null then
     insert into public.sala_juegos_records(cedula,mejor_puntaje,ultimo_puntaje,partidas,puntos_acumulados,actualizado_en,mejorado_en)
     values(p_ced,p_puntaje,0,0,0,now(),now())
     on conflict(cedula) do update set
       mejor_puntaje=greatest(public.sala_juegos_records.mejor_puntaje,excluded.mejor_puntaje),
       actualizado_en=now(),
       mejorado_en=case when excluded.mejor_puntaje>public.sala_juegos_records.mejor_puntaje then now() else public.sala_juegos_records.mejorado_en end;
   else
     update public.sala_juegos_records set
       mejor_puntaje=greatest(mejor_puntaje,p_puntaje),
       actualizado_en=case when v_new_best then now() else actualizado_en end,
       mejorado_en=case when v_new_best then now() else mejorado_en end
     where cedula=p_ced;
   end if;
   update public.sala_juegos_partidas set finalizada_en=now(),puntaje=p_puntaje,puntos_otorgados=0 where id=p_sesion;
   select * into v_record from public.sala_juegos_records where cedula=p_ced;
   v_daily_after:=v_daily_before;
   return jsonb_build_object(
     'score',p_puntaje,'previous_score',v_previous_score,'record',coalesce(v_record.mejor_puntaje,0),
     'new_record',v_new_best,'beat_previous',v_new_best,'points_earned',0,'completion_bonus',0,
     'points_per_record',coalesce(v_points,2),'points_total',coalesce(v_record.puntos_acumulados,0),
     'sessions',coalesce(v_record.partidas,0),'first_session',false,
     'daily_points_earned',v_daily_after,'daily_points_remaining',greatest(0,v_daily_limit-v_daily_after),
     'daily_points_limit',v_daily_limit,'replay',true
   );
 end if;

 if v_record.cedula is null then
   insert into public.sala_juegos_records(cedula,mejor_puntaje,ultimo_puntaje,partidas,actualizado_en,mejorado_en)
   values(p_ced,p_puntaje,p_puntaje,1,now(),now());
 else
   v_previous_score:=v_record.ultimo_puntaje;
   v_beat_previous:=p_puntaje>v_previous_score;
   v_new_best:=p_puntaje>v_record.mejor_puntaje;
   if v_beat_previous then v_reward:=least(coalesce(v_points,2),greatest(0,v_daily_limit-v_daily_before)); end if;
   update public.sala_juegos_records set
     mejor_puntaje=greatest(mejor_puntaje,p_puntaje),ultimo_puntaje=p_puntaje,
     partidas=partidas+1,puntos_acumulados=puntos_acumulados+v_reward,actualizado_en=now(),
     mejorado_en=case when v_new_best then now() else mejorado_en end
   where cedula=p_ced;
 end if;
 update public.sala_juegos_partidas set finalizada_en=now(),puntaje=p_puntaje,puntos_otorgados=v_reward where id=p_sesion;
 if v_reward>0 then
   insert into public.sala_juegos_recompensas(cedula,partida_id,mes,puntos) values(p_ced,p_sesion,v_month,v_reward);
 end if;
 select coalesce(b.puntos,0) into v_completion_bonus from public.sala_juegos_bonos_finalizacion b where b.partida_id=p_sesion;
 v_completion_bonus:=coalesce(v_completion_bonus,0);
 v_daily_after:=v_daily_before+v_reward;
 select * into v_record from public.sala_juegos_records where cedula=p_ced;
 return jsonb_build_object(
   'score',p_puntaje,'previous_score',v_previous_score,'record',v_record.mejor_puntaje,
   'new_record',v_new_best,'beat_previous',v_beat_previous,'points_earned',v_reward+v_completion_bonus,
   'completion_bonus',v_completion_bonus,'points_per_record',coalesce(v_points,2),
   'points_total',v_record.puntos_acumulados,'sessions',v_record.partidas,'first_session',v_record.partidas=1,
   'daily_points_earned',v_daily_after,'daily_points_remaining',greatest(0,v_daily_limit-v_daily_after),
   'daily_points_limit',v_daily_limit,'replay',false
 );
end;
$function$;
