-- STOP: evita que cada voto bloquee toda la sala y reduce el payload de estado.
-- Cada participante solo necesita recibir sus propios votos; los votos de otros
-- usuarios no se usan en su interfaz. El cierre de revisión se reclama una sola vez.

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
 select * into s from public.stop_salas where id=p_sala;

 if s.id is null or not exists(
   select 1 from public.stop_jugadores
   where sala_id=p_sala and cedula=p_ced and unido
 ) then
   raise exception 'No perteneces a esta sala';
 end if;

 if s.estado='jugando'
    and s.ronda_iniciada_en + make_interval(secs=>s.tiempo_limite_segundos)<=now() then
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
         'round',s.ronda_actual,'letter',s.letra,'ended_at',now(),
         'reason','Tiempo agotado sin respuestas para revisar',
         'players',(
           select coalesce(jsonb_agg(jsonb_build_object(
             'cedula',j.cedula,'name',j.nombre,'points',0,'potential',0,'lost',0,'detail','[]'::jsonb
           ) order by j.nombre),'[]'::jsonb)
           from public.stop_jugadores j where j.sala_id=p_sala and j.unido
         )
       );
       if s.ronda_actual<s.rondas_totales then
         update public.stop_salas
            set resumen_rondas=resumen_rondas||jsonb_build_array(summary),estado='entre_rondas'
          where id=p_sala returning * into s;
       else
         select coalesce(array_agg(cedula),'{}')
           into winners
           from public.stop_jugadores
          where sala_id=p_sala and unido
            and puntos_sesion=(select max(puntos_sesion) from public.stop_jugadores where sala_id=p_sala and unido)
            and (select max(puntos_sesion) from public.stop_jugadores where sala_id=p_sala and unido)>0;

         if cardinality(winners)>0 and s.puntos_ganador>0 then
           month_key:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
           foreach winner_ced in array winners loop
             insert into public.sala_juegos_partidas(cedula,iniciada_en,finalizada_en,puntaje,puntos_otorgados)
             select winner_ced,s.iniciada_en,now(),least(j.puntos_sesion,500),s.puntos_ganador
               from public.stop_jugadores j
              where j.sala_id=p_sala and j.cedula=winner_ced
             returning id into partida;
             insert into public.sala_juegos_recompensas(cedula,partida_id,mes,puntos)
             values(winner_ced,partida,month_key,s.puntos_ganador);
           end loop;
         end if;

         update public.stop_salas
            set resumen_rondas=resumen_rondas||jsonb_build_array(summary),
                estado='finalizada',ganador_cedulas=winners
          where id=p_sala returning * into s;
       end if;
     end if;
   else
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
   -- El cliente solo consulta los votos que él mismo emitió.
   'votes',case when s.estado in ('revision','entre_rondas','finalizada') then coalesce((
     select jsonb_agg(jsonb_build_object(
       'reviewer',v.revisor_cedula,'author',v.autor_cedula,
       'category',v.categoria,'valid',v.valida
     ))
     from public.stop_votos v
     where v.sala_id=p_sala and v.revisor_cedula=p_ced
   ),'[]'::jsonb) else '[]'::jsonb end
 );
end;
$$;

create or replace function public.stop_votar(
 p_ced text,p_clave text,p_sala uuid,p_autor text,p_categoria text,p_valida boolean
)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare
 s public.stop_salas%rowtype;
 expected integer;
 actual integer;
 pl record;
 ans record;
 yes_n integer;
 no_n integer;
 dup_n integer;
 potential_dup_n integer;
 score_n integer;
 potential_n integer;
 winners text[]:='{}';
 winner_ced text;
 partida uuid;
 month_key text;
 detail jsonb;
 summary jsonb;
begin
 perform public._user(p_ced,p_clave);

 -- No se bloquea la sala por cada voto. Las filas de voto tienen clave única
 -- por revisor/respuesta y se pueden insertar concurrentemente.
 select * into s from public.stop_salas where id=p_sala;
 if s.id is null or s.estado<>'revision' then
   raise exception 'La revisión ya terminó';
 end if;
 if p_autor=p_ced then raise exception 'No puedes revisar tu propia respuesta'; end if;
 if not exists(
   select 1 from public.stop_jugadores
   where sala_id=p_sala and cedula=p_ced and unido
 ) then
   raise exception 'No perteneces a esta sala';
 end if;
 if not exists(
   select 1 from public.stop_respuestas r
   where r.sala_id=p_sala and r.cedula=p_autor
     and length(btrim(coalesce(r.respuestas->>p_categoria,'')))>0
 ) then
   raise exception 'Esta respuesta no existe';
 end if;

 insert into public.stop_votos(sala_id,revisor_cedula,autor_cedula,categoria,valida)
 values(p_sala,p_ced,p_autor,p_categoria,p_valida)
 on conflict(sala_id,revisor_cedula,autor_cedula,categoria)
 do update set valida=excluded.valida,votada_en=now();

 select coalesce(sum((
   select count(*) from jsonb_each_text(r.respuestas) e
   where length(btrim(e.value))>0
 )),0)*greatest(0,(
   select count(*)-1 from public.stop_jugadores
   where sala_id=p_sala and unido
 ))
 into expected
 from public.stop_respuestas r where r.sala_id=p_sala;

 select count(*) into actual
 from public.stop_votos where sala_id=p_sala;

 if expected>0 and actual>=expected then
   -- Reclamo atómico del cierre: solo un voto puede tomar revision -> siguiente
   -- estado. El cálculo y el cambio de estado se confirman en la misma transacción.
   update public.stop_salas
      set estado=case when ronda_actual<rondas_totales then 'entre_rondas' else 'finalizada' end
    where id=p_sala and estado='revision'
    returning * into s;

   if found then
     for pl in
       select cedula from public.stop_jugadores
       where sala_id=p_sala and unido
     loop
       score_n:=0;
       potential_n:=0;
       detail:='[]'::jsonb;

       for ans in
         select e.key category,e.value answer
         from public.stop_respuestas r
         cross join lateral jsonb_each_text(r.respuestas) e
         where r.sala_id=p_sala and r.cedula=pl.cedula
           and length(btrim(e.value))>0
       loop
         select count(*) filter(where valida),count(*) filter(where not valida)
           into yes_n,no_n
         from public.stop_votos
         where sala_id=p_sala and autor_cedula=pl.cedula and categoria=ans.category;

         select count(*) into dup_n
         from public.stop_respuestas r
         where r.sala_id=p_sala
           and length(btrim(coalesce(r.respuestas->>ans.category,'')))>0
           and lower(regexp_replace(btrim(r.respuestas->>ans.category),'[[:space:]]+',' ','g'))
               =lower(regexp_replace(btrim(ans.answer),'[[:space:]]+',' ','g'))
           and (
             select count(*) filter(where valida)
             from public.stop_votos v
             where v.sala_id=p_sala and v.autor_cedula=r.cedula and v.categoria=ans.category
           ) > (
             select count(*) filter(where not valida)
             from public.stop_votos v
             where v.sala_id=p_sala and v.autor_cedula=r.cedula and v.categoria=ans.category
           );

         select count(*) into potential_dup_n
         from public.stop_respuestas r
         where r.sala_id=p_sala
           and length(btrim(coalesce(r.respuestas->>ans.category,'')))>0
           and lower(regexp_replace(btrim(r.respuestas->>ans.category),'[[:space:]]+',' ','g'))
               =lower(regexp_replace(btrim(ans.answer),'[[:space:]]+',' ','g'));

         potential_n:=potential_n+case when potential_dup_n>1 then 50 else 100 end;

         if yes_n>no_n then
           score_n:=score_n+case when dup_n>1 then 50 else 100 end;
           detail:=detail||jsonb_build_array(jsonb_build_object(
             'category',ans.category,'answer',ans.answer,'valid',true,
             'points',case when dup_n>1 then 50 else 100 end,
             'potential',case when potential_dup_n>1 then 50 else 100 end,
             'reason',case when dup_n>1 then 'Respuesta repetida: vale 50 puntos' else 'Respuesta válida y única: vale 100 puntos' end
           ));
         else
           detail:=detail||jsonb_build_array(jsonb_build_object(
             'category',ans.category,'answer',ans.answer,'valid',false,'points',0,
             'potential',case when potential_dup_n>1 then 50 else 100 end,
             'reason','Respuesta rechazada en la revisión'
           ));
         end if;
       end loop;

       update public.stop_jugadores
          set puntos_ronda=score_n,
              puntos_potenciales=potential_n,
              puntos_perdidos=greatest(potential_n-score_n,0),
              detalle_puntos=detail,
              puntos_sesion=puntos_sesion+score_n,
              potencial_sesion=potencial_sesion+potential_n,
              perdidos_sesion=perdidos_sesion+greatest(potential_n-score_n,0)
        where sala_id=p_sala and cedula=pl.cedula;
     end loop;

     select jsonb_build_object(
       'round',s.ronda_actual,'letter',s.letra,'ended_at',now(),
       'reason',case
         when s.stop_en >= s.ronda_iniciada_en + make_interval(secs=>s.tiempo_limite_segundos)
         then 'Tiempo agotado; considerar repetir' else null end,
       'players',(
         select coalesce(jsonb_agg(jsonb_build_object(
           'cedula',j.cedula,'name',j.nombre,'points',j.puntos_ronda,
           'potential',j.puntos_potenciales,'lost',j.puntos_perdidos,
           'session_points',j.puntos_sesion,'detail',j.detalle_puntos
         ) order by j.nombre),'[]'::jsonb)
         from public.stop_jugadores j
         where j.sala_id=p_sala and j.unido
       )
     ) into summary;

     if s.ronda_actual<s.rondas_totales then
       update public.stop_salas
          set resumen_rondas=resumen_rondas||jsonb_build_array(summary)
        where id=p_sala;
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
          set resumen_rondas=resumen_rondas||jsonb_build_array(summary),
              ganador_cedulas=winners
        where id=p_sala;
     end if;
   end if;
 end if;

 return jsonb_build_object(
   'votes_received',actual,
   'votes_required',expected,
   'finished',expected>0 and actual>=expected
 );
end;
$$;

revoke all on function public.stop_estado(text,text,uuid) from public;
grant execute on function public.stop_estado(text,text,uuid) to anon,authenticated;
revoke all on function public.stop_votar(text,text,uuid,text,text,boolean) from public;
grant execute on function public.stop_votar(text,text,uuid,text,text,boolean) to anon,authenticated;
