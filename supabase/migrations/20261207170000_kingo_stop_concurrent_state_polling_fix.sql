-- STOP: evita bloquear la sala en cada sondeo de estado de cada jugador.
-- La transición por vencimiento se reclama con UPDATE condicional: solo un cliente
-- procesa el cierre de ronda; las demás lecturas observan el estado ya actualizado.
create or replace function public.stop_estado(p_ced text,p_clave text,p_sala uuid)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare
 s public.stop_salas%rowtype;
 expected integer;
 response_count integer;
 summary jsonb;
 winners text[]:='{}';
 winner_ced text;
 partida uuid;
 month_key text;
begin
 perform public._user(p_ced,p_clave);

 -- Esta lectura es deliberadamente sin FOR UPDATE. Los jugadores consultan
 -- esta función periódicamente; bloquear la fila aquí serializaba todos los
 -- sondeos y las escrituras de respuestas/votos de una misma sala.
 select * into s from public.stop_salas where id=p_sala;

 if s.id is null or not exists(
   select 1 from public.stop_jugadores
   where sala_id=p_sala and cedula=p_ced and unido
 ) then
   raise exception 'No perteneces a esta sala';
 end if;

 if s.estado='jugando'
    and s.ronda_iniciada_en + make_interval(secs=>s.tiempo_limite_segundos)<=now() then

   -- Reclamo atómico del vencimiento. Solo una petición puede cambiar
   -- jugando -> revision y ejecutar el cálculo del cierre por tiempo.
   update public.stop_salas
      set estado='revision',stop_en=now()
    where id=p_sala
      and estado='jugando'
      and ronda_iniciada_en + make_interval(secs=>tiempo_limite_segundos)<=now()
    returning * into s;

   if found then
     select count(*) into response_count
       from public.stop_respuestas where sala_id=p_sala;

     select coalesce(sum((
       select count(*) from jsonb_each_text(r.respuestas) e
       where length(btrim(e.value))>0
     )),0)
       into expected
       from public.stop_respuestas r where r.sala_id=p_sala;

     if response_count=0 or expected=0 then
       update public.stop_jugadores
          set puntos_ronda=0,puntos_potenciales=0,puntos_perdidos=0,detalle_puntos='[]'::jsonb
        where sala_id=p_sala;

       summary:=jsonb_build_object(
         'round',s.ronda_actual,
         'letter',s.letra,
         'ended_at',now(),
         'reason','Tiempo agotado sin respuestas para revisar',
         'players',(
           select coalesce(jsonb_agg(jsonb_build_object(
             'cedula',j.cedula,'name',j.nombre,'points',0,'potential',0,'lost',0,'detail','[]'::jsonb
           ) order by j.nombre),'[]'::jsonb)
           from public.stop_jugadores j
           where j.sala_id=p_sala and j.unido
         )
       );

       update public.stop_salas
          set resumen_rondas=resumen_rondas||jsonb_build_array(summary)
        where id=p_sala;

       if s.ronda_actual<s.rondas_totales then
         update public.stop_salas set estado='entre_rondas'
          where id=p_sala returning * into s;
       else
         select coalesce(array_agg(cedula),'{}')
           into winners
           from public.stop_jugadores
          where sala_id=p_sala and unido
            and puntos_sesion=(
              select max(puntos_sesion) from public.stop_jugadores
              where sala_id=p_sala and unido
            )
            and (
              select max(puntos_sesion) from public.stop_jugadores
              where sala_id=p_sala and unido
            )>0;

         if cardinality(winners)>0 and s.puntos_ganador>0 then
           month_key:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
           foreach winner_ced in array winners loop
             insert into public.sala_juegos_partidas(
               cedula,iniciada_en,finalizada_en,puntaje,puntos_otorgados
             )
             select winner_ced,s.iniciada_en,now(),least(j.puntos_sesion,500),s.puntos_ganador
               from public.stop_jugadores j
              where j.sala_id=p_sala and j.cedula=winner_ced
             returning id into partida;

             insert into public.sala_juegos_recompensas(cedula,partida_id,mes,puntos)
             values(winner_ced,partida,month_key,s.puntos_ganador);
           end loop;
         end if;

         update public.stop_salas
            set estado='finalizada',ganador_cedulas=winners
          where id=p_sala returning * into s;
       end if;
     end if;
   else
     -- Otro jugador ya procesó el vencimiento mientras esta petición esperaba.
     select * into s from public.stop_salas where id=p_sala;
   end if;
 end if;

 return jsonb_build_object(
   'room',jsonb_build_object(
     'id',s.id,'code',s.codigo,'creator',s.creador_cedula,'status',s.estado,
     'categories',s.categorias,'letter',s.letra,'points_winner',s.puntos_ganador,
     'stop_at',s.stop_en,'winners',to_jsonb(s.ganador_cedulas),
     'round',s.ronda_actual,'rounds_total',s.rondas_totales,
     'time_limit',s.tiempo_limite_segundos,'round_started_at',s.ronda_iniciada_en,
     'rounds_summary',s.resumen_rondas,
     'remaining_seconds',case when s.estado='jugando'
       then greatest(0,ceil(extract(epoch from (
         s.ronda_iniciada_en+make_interval(secs=>s.tiempo_limite_segundos)-now()
       )))::integer)
       else 0 end
   ),
   'me',p_ced,
   'players',coalesce((
     select jsonb_agg(jsonb_build_object(
       'cedula',j.cedula,'name',j.nombre,'joined',j.unido,'points',j.puntos_ronda,
       'potential',j.puntos_potenciales,'lost',j.puntos_perdidos,'detail',j.detalle_puntos,
       'session_points',j.puntos_sesion,'session_potential',j.potencial_sesion,
       'session_lost',j.perdidos_sesion
     ) order by j.unido_en nulls last,j.nombre)
     from public.stop_jugadores j where j.sala_id=p_sala
   ),'[]'::jsonb),
   'my_answers',(
     select r.respuestas from public.stop_respuestas r
     where r.sala_id=p_sala and r.cedula=p_ced
   ),
   'answers',case when s.estado in ('revision','entre_rondas','finalizada') then coalesce((
     select jsonb_agg(jsonb_build_object(
       'cedula',r.cedula,'name',j.nombre,'answers',r.respuestas
     ) order by j.nombre)
     from public.stop_respuestas r
     join public.stop_jugadores j on j.sala_id=r.sala_id and j.cedula=r.cedula
     where r.sala_id=p_sala
   ),'[]'::jsonb) else '[]'::jsonb end,
   'votes',case when s.estado in ('revision','entre_rondas','finalizada') then coalesce((
     select jsonb_agg(jsonb_build_object(
       'reviewer',v.revisor_cedula,'author',v.autor_cedula,
       'category',v.categoria,'valid',v.valida
     ))
     from public.stop_votos v where v.sala_id=p_sala
   ),'[]'::jsonb) else '[]'::jsonb end
 );
end;
$$;

revoke all on function public.stop_estado(text,text,uuid) from public;
grant execute on function public.stop_estado(text,text,uuid) to anon,authenticated;
