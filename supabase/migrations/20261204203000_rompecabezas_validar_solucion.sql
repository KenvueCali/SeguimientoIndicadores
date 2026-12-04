
drop function if exists public.rompecabezas_finalizar(text,text,uuid);
create or replace function public.rompecabezas_finalizar(p_ced text,p_clave text,p_intento uuid,p_solucion integer[])
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_attempt public.rompecabezas_intentos%rowtype; v_reward integer:=0; v_partida uuid; v_already boolean:=false; v_elapsed integer; v_total integer;
begin
 perform public._user(p_ced,p_clave);
 if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en la Sala de juegos'; end if;
 perform pg_advisory_xact_lock(hashtext('rompecabezas:'||p_ced));
 select * into v_attempt from public.rompecabezas_intentos where id=p_intento and cedula=p_ced and finalizada_en is null for update;
 if v_attempt.id is null then raise exception 'La partida no existe o ya fue cerrada'; end if;
 if coalesce(array_length(p_solucion,1),0)<>v_attempt.piezas or exists(
   select 1 from unnest(p_solucion) with ordinality as s(pieza,posicion)
   where s.pieza is null or s.pieza<>s.posicion-1
 ) then raise exception 'El tablero no tiene todas las fichas en su posición correcta'; end if;
 v_elapsed:=extract(epoch from(clock_timestamp()-v_attempt.iniciada_en));
 if v_elapsed<greatest(8,ceil(v_attempt.piezas*0.55)::integer) then raise exception 'Sigue armando el rompecabezas antes de reclamar los puntos'; end if;
 if v_elapsed>14400 then raise exception 'La partida expiró. Inicia una nueva partida'; end if;
 v_already:=exists(select 1 from public.rompecabezas_completados where cedula=p_ced and nivel_id=v_attempt.nivel_id);
 if not v_already then
  v_reward:=v_attempt.puntos_configurados;
  insert into public.sala_juegos_partidas(cedula,iniciada_en,finalizada_en,puntaje,puntos_otorgados,nivel_id,es_repeticion)
  values(p_ced,v_attempt.iniciada_en,now(),1,v_reward,null,false) returning id into v_partida;
  if v_reward>0 then
   insert into public.sala_juegos_recompensas(cedula,partida_id,mes,puntos)
   values(p_ced,v_partida,to_char(now() at time zone 'America/Bogota','YYYY-MM'),v_reward);
  end if;
  insert into public.rompecabezas_completados(cedula,nivel_id,imagen_id,intento_id,puntos)
  values(p_ced,v_attempt.nivel_id,v_attempt.imagen_id,p_intento,v_reward);
 end if;
 update public.rompecabezas_intentos set finalizada_en=now(),puntos_otorgados=v_reward where id=p_intento;
 select coalesce(sum(puntos),0) into v_total from public.sala_juegos_recompensas where cedula=p_ced;
 return jsonb_build_object('completed',true,'already_completed',v_already,'points_earned',v_reward,'points_total',v_total,'elapsed_seconds',v_elapsed);
end; $$;
revoke all on function public.rompecabezas_finalizar(text,text,uuid,integer[]) from public;
grant execute on function public.rompecabezas_finalizar(text,text,uuid,integer[]) to anon,authenticated;
