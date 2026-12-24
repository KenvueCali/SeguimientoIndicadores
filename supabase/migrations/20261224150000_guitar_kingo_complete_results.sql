-- Guitar KINGO: exigir que el resultado resuelva todas las notas.
-- Evita acreditar partidas con conteos incompletos o puntuaciones superiores a los aciertos.
CREATE OR REPLACE FUNCTION public.guitar_kingo_finalizar(
 p_ced text, p_clave text, p_sesion uuid, p_puntaje integer, p_aciertos integer, p_fallos integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
declare
 v_s public.guitar_kingo_sesiones%rowtype;
 v_song public.guitar_kingo_canciones%rowtype;
 v_elapsed numeric;
 v_reward integer:=0;
 v_today integer:=0;
 v_month text:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
begin
 perform public._user(p_ced,p_clave);
 perform pg_advisory_xact_lock(hashtext(p_ced));
 select * into v_s
 from public.guitar_kingo_sesiones
 where id=p_sesion and cedula=p_ced and finalizada_en is null
 for update;
 if v_s.id is null then
   raise exception 'La partida no existe o ya fue cerrada';
 end if;
 select * into v_song from public.guitar_kingo_canciones where id=v_s.cancion_id;
 if v_song.id is null or v_s.notas_totales<=0 then
   raise exception 'La canción no tiene una secuencia válida';
 end if;
 v_elapsed:=extract(epoch from (clock_timestamp()-v_s.iniciada_en));
 if v_elapsed<greatest(10,(v_s.duracion_ms::numeric/1000)-3) then
   raise exception 'Debes completar la canción antes de guardar el resultado';
 end if;
 if p_puntaje is null or p_puntaje<0 or p_puntaje>v_s.notas_totales*100
   or p_aciertos is null or p_aciertos<0 or p_aciertos>v_s.notas_totales
   or p_fallos is null or p_fallos<0 or p_fallos>v_s.notas_totales
   or p_aciertos+p_fallos<>v_s.notas_totales
   or p_puntaje>p_aciertos*100 then
   raise exception 'Resultado de partida incompleto o no válido';
 end if;
 select coalesce(sum(puntos),0)::integer into v_today
 from public.sala_juegos_recompensas
 where cedula=p_ced
 and (creada_en at time zone 'America/Bogota')::date=(now() at time zone 'America/Bogota')::date;
 if p_aciertos>0 then
   v_reward:=least(v_song.puntos_por_partida,greatest(0,100-v_today));
 end if;
 update public.guitar_kingo_sesiones
 set finalizada_en=now(),puntaje=p_puntaje,aciertos=p_aciertos,fallos=p_fallos,puntos_otorgados=v_reward
 where id=p_sesion;
 update public.sala_juegos_partidas
 set finalizada_en=now(),puntaje=p_puntaje,puntos_otorgados=v_reward
 where id=v_s.partida_id;
 if v_reward>0 then
   insert into public.guitar_kingo_recompensas(sesion_id,cedula,puntos)
   values(p_sesion,p_ced,v_reward);
   insert into public.sala_juegos_recompensas(id,cedula,partida_id,mes,puntos)
   values(nextval('public.mecanografia_recompensas_id_seq'),p_ced,v_s.partida_id,v_month,v_reward);
 end if;
 return jsonb_build_object(
   'score',p_puntaje,'hits',p_aciertos,'misses',p_fallos,'points_earned',v_reward,
   'points_today',v_today+v_reward,'points_remaining',greatest(0,100-v_today-v_reward),'month',v_month
 );
end
$function$;
