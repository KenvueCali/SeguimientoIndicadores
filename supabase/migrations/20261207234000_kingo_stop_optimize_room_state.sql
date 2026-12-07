-- STOP: calcula la cola de validación en una sola agregación por consulta.
create or replace function public.stop_estado(p_ced text,p_clave text,p_sala uuid)
returns jsonb language plpgsql security definer set search_path=public,extensions
as $function$
declare
 s public.stop_salas%rowtype; expected integer; response_count integer; summary jsonb;
 winners text[]:='{}'; winner_ced text; partida uuid; month_key text;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.stop_salas where id=p_sala;
 if s.id is null or not exists(select 1 from public.stop_jugadores where sala_id=p_sala and cedula=p_ced and unido) then
   raise exception 'No perteneces a esta sala';
 end if;
 if s.estado='jugando' and s.ronda_iniciada_en+make_interval(secs=>s.tiempo_limite_segundos)<=now() then
   update public.stop_salas set estado='revision',stop_en=now()
   where id=p_sala and estado='jugando'
     and ronda_iniciada_en+make_interval(secs=>tiempo_limite_segundos)<=now()
   returning * into s;
   if found then
     select count(*) into response_count from public.stop_respuestas where sala_id=p_sala;
     select coalesce(sum(x.answer_count),0)::integer into expected from (
       select r.cedula,count(*)::integer answer_count from public.stop_respuestas r
       cross join lateral jsonb_each_text(r.respuestas) e
       where r.sala_id=p_sala and length(btrim(e.value))>0 group by r.cedula
     ) x;
     if response_count=0 or expected=0 then
       update public.stop_jugadores set puntos_ronda=0,puntos_potenciales=0,puntos_perdidos=0,detalle_puntos='[]'::jsonb where sala_id=p_sala;
       summary:=jsonb_build_object('round',s.ronda_actual,'letter',s.letra,'ended_at',now(),
         'reason','Tiempo agotado sin respuestas para revisar',
         'players',(select coalesce(jsonb_agg(jsonb_build_object('cedula',j.cedula,'name',j.nombre,'points',0,'potential',0,'lost',0,'detail','[]'::jsonb) order by j.nombre),'[]'::jsonb) from public.stop_jugadores j where j.sala_id=p_sala and j.unido));
       if s.ronda_actual<s.rondas_totales then
         update public.stop_salas set resumen_rondas=resumen_rondas||jsonb_build_array(summary),estado='entre_rondas' where id=p_sala returning * into s;
       else
         select coalesce(array_agg(j.cedula),'{}') into winners from public.stop_jugadores j
         where j.sala_id=p_sala and j.unido
           and j.puntos_sesion=(select max(j2.puntos_sesion) from public.stop_jugadores j2 where j2.sala_id=p_sala and j2.unido)
           and (select max(j2.puntos_sesion) from public.stop_jugadores j2 where j2.sala_id=p_sala and j2.unido)>0;
         if cardinality(winners)>0 and s.puntos_ganador>0 then
           month_key:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
           foreach winner_ced in array winners loop
             insert into public.sala_juegos_partidas(cedula,iniciada_en,finalizada_en,puntaje,puntos_otorgados)
             select winner_ced,s.iniciada_en,now(),least(j.puntos_sesion,500),s.puntos_ganador from public.stop_jugadores j
             where j.sala_id=p_sala and j.cedula=winner_ced returning id into partida;
             insert into public.sala_juegos_recompensas(cedula,partida_id,mes,puntos) values(winner_ced,partida,month_key,s.puntos_ganador);
           end loop;
         end if;
         update public.stop_salas set resumen_rondas=resumen_rondas||jsonb_build_array(summary),estado='finalizada',ganador_cedulas=winners
         where id=p_sala returning * into s;
       end if;
     end if;
   else select * into s from public.stop_salas where id=p_sala;
   end if;
 end if;
 return jsonb_build_object(
  'room',jsonb_build_object('id',s.id,'code',s.codigo,'creator',s.creador_cedula,'status',s.estado,
   'categories',s.categorias,'letter',s.letra,'points_winner',s.puntos_ganador,'stop_at',s.stop_en,
   'winners',to_jsonb(s.ganador_cedulas),'round',s.ronda_actual,'rounds_total',s.rondas_totales,
   'time_limit',s.tiempo_limite_segundos,'round_started_at',s.ronda_iniciada_en,'rounds_summary',s.resumen_rondas,
   'remaining_seconds',case when s.estado='jugando' then greatest(0,ceil(extract(epoch from (s.ronda_iniciada_en+make_interval(secs=>s.tiempo_limite_segundos)-now())))::integer else 0 end),
  'me',p_ced,
  'players',coalesce((select jsonb_agg(jsonb_build_object('cedula',j.cedula,'name',j.nombre,'joined',j.unido,'points',j.puntos_ronda,
    'potential',j.puntos_potenciales,'lost',j.puntos_perdidos,'detail',j.detalle_puntos,'session_points',j.puntos_sesion,
    'session_potential',j.potencial_sesion,'session_lost',j.perdidos_sesion) order by j.unido_en nulls last,j.nombre)
    from public.stop_jugadores j where j.sala_id=p_sala),'[]'::jsonb),
  'my_answers',(select r.respuestas from public.stop_respuestas r where r.sala_id=p_sala and r.cedula=p_ced),
  'answers',case when s.estado in ('revision','entre_rondas','finalizada') then coalesce((select jsonb_agg(jsonb_build_object('cedula',r.cedula,'name',j.nombre,'answers',r.respuestas) order by j.nombre)
    from public.stop_respuestas r join public.stop_jugadores j on j.sala_id=r.sala_id and j.cedula=r.cedula where r.sala_id=p_sala),'[]'::jsonb) else '[]'::jsonb end,
  'votes',case when s.estado in ('revision','entre_rondas','finalizada') then coalesce((select jsonb_agg(jsonb_build_object('reviewer',v.revisor_cedula,'author',v.autor_cedula,'category',v.categoria,'valid',v.valida)
    from public.stop_votos v where v.sala_id=p_sala and v.revisor_cedula=p_ced),'[]'::jsonb) else '[]'::jsonb end,
  'validation',(with answer_counts as (
    select r.cedula,count(*)::integer answer_count from public.stop_respuestas r cross join lateral jsonb_each_text(r.respuestas) e
    where r.sala_id=p_sala and length(btrim(e.value))>0 group by r.cedula
   ), total as (select coalesce(sum(answer_count),0)::integer answer_count from answer_counts),
   vote_counts as (select v.revisor_cedula,count(*)::integer completed from public.stop_votos v where v.sala_id=p_sala group by v.revisor_cedula),
   review_stats as (select j.cedula,j.nombre,row_number() over(order by j.unido_en nulls last,j.cedula) orden,
     greatest(0,t.answer_count-coalesce(ac.answer_count,0))::integer required,coalesce(vc.completed,0)::integer completed
     from public.stop_jugadores j cross join total t left join answer_counts ac on ac.cedula=j.cedula
     left join vote_counts vc on vc.revisor_cedula=j.cedula where j.sala_id=p_sala and j.unido),
   current_turn as (select rs.cedula from review_stats rs where rs.completed<rs.required order by rs.orden limit 1)
   select jsonb_build_object('current_reviewer',(select ct.cedula from current_turn ct),
    'queue',coalesce((select jsonb_agg(jsonb_build_object('cedula',q.cedula,'name',q.nombre,'required',q.required,'completed',q.completed,
      'status',case when q.completed>=q.required then 'completed' when q.cedula=(select ct.cedula from current_turn ct) then 'active' else 'waiting' end) order by q.orden)
      from review_stats q where q.required>0),'[]'::jsonb)))
 );
end;
$function$;
revoke all on function public.stop_estado(text,text,uuid) from public;
grant execute on function public.stop_estado(text,text,uuid) to anon,authenticated;
