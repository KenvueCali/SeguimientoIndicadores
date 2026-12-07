-- KINGO STOP: duración por ronda, sesiones de varias rondas y resumen acumulado.
alter table public.stop_salas
  add column if not exists tiempo_limite_segundos integer not null default 120,
  add column if not exists rondas_totales integer not null default 1,
  add column if not exists ronda_actual integer not null default 1,
  add column if not exists ronda_iniciada_en timestamptz,
  add column if not exists resumen_rondas jsonb not null default '[]'::jsonb;
alter table public.stop_jugadores
  add column if not exists puntos_sesion integer not null default 0,
  add column if not exists potencial_sesion integer not null default 0,
  add column if not exists perdidos_sesion integer not null default 0;
alter table public.stop_salas drop constraint if exists stop_salas_estado_check;
alter table public.stop_salas add constraint stop_salas_estado_check check (estado in ('lobby','jugando','revision','entre_rondas','finalizada'));

create or replace function public.stop_configurar_sesion(p_ced text,p_clave text,p_sala uuid,p_tiempo_segundos integer,p_rondas integer)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare s public.stop_salas%rowtype;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.stop_salas where id=p_sala for update;
 if s.id is null or s.creador_cedula<>p_ced or s.estado<>'lobby' then raise exception 'Solo el creador puede configurar una sala antes de iniciar'; end if;
 if p_tiempo_segundos is null or p_tiempo_segundos<15 or p_tiempo_segundos>600 then raise exception 'El tiempo debe estar entre 15 segundos y 10 minutos'; end if;
 if p_rondas is null or p_rondas<1 or p_rondas>20 then raise exception 'La sesión debe tener entre 1 y 20 rondas'; end if;
 update public.stop_salas set tiempo_limite_segundos=p_tiempo_segundos,rondas_totales=p_rondas where id=p_sala;
 return jsonb_build_object('tiempo_segundos',p_tiempo_segundos,'rondas',p_rondas);
end; $$;

create or replace function public.stop_iniciar(p_ced text,p_clave text,p_sala uuid,p_letra text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare s public.stop_salas%rowtype; n integer; alphabet text:='ABCDEFGHIJKLMNÑOPQRSTUVWXYZ'; letter text; next_round integer;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.stop_salas where id=p_sala for update;
 if s.creador_cedula<>p_ced then raise exception 'Solo el creador puede iniciar la ronda'; end if;
 if s.estado not in ('lobby','entre_rondas') then raise exception 'La ronda no está lista para iniciar'; end if;
 select count(*) into n from public.stop_jugadores where sala_id=p_sala and unido;
 if n<2 then raise exception 'Se necesitan al menos 2 jugadores'; end if;
 next_round:=case when s.estado='entre_rondas' then s.ronda_actual+1 else 1 end;
 if next_round>s.rondas_totales then raise exception 'La sesión ya completó todas sus rondas'; end if;
 if upper(coalesce(p_letra,'ALEATORIA'))='ALEATORIA' then letter:=substr(alphabet,1+floor(random()*length(alphabet))::integer,1);
 else letter:=upper(btrim(p_letra)); if length(letter)<>1 or position(letter in alphabet)=0 then raise exception 'Selecciona una letra válida'; end if; end if;
 delete from public.stop_votos where sala_id=p_sala;
 delete from public.stop_respuestas where sala_id=p_sala;
 update public.stop_jugadores set puntos_ronda=0,puntos_potenciales=0,puntos_perdidos=0,detalle_puntos='[]'::jsonb where sala_id=p_sala;
 update public.stop_salas set estado='jugando',letra=letter,ronda_actual=next_round,
   iniciada_en=coalesce(iniciada_en,now()),ronda_iniciada_en=now(),stop_en=null where id=p_sala;
 return jsonb_build_object('letter',letter,'round',next_round,'rounds',s.rondas_totales);
end; $$;

create or replace function public.stop_estado(p_ced text,p_clave text,p_sala uuid)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare s public.stop_salas%rowtype; expected integer; response_count integer; summary jsonb;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.stop_salas where id=p_sala for update;
 if s.id is null or not exists(select 1 from public.stop_jugadores where sala_id=p_sala and cedula=p_ced and unido) then raise exception 'No perteneces a esta sala'; end if;
 if s.estado='jugando' and s.ronda_iniciada_en + make_interval(secs=>s.tiempo_limite_segundos)<=now() then
   update public.stop_salas set estado='revision',stop_en=now() where id=p_sala returning * into s;
   select count(*) into response_count from public.stop_respuestas where sala_id=p_sala;
   select coalesce(sum((select count(*) from jsonb_each_text(r.respuestas) e where length(btrim(e.value))>0)),0) into expected from public.stop_respuestas r where r.sala_id=p_sala;
   if response_count=0 or expected=0 then
     update public.stop_jugadores set puntos_ronda=0,puntos_potenciales=0,puntos_perdidos=0,detalle_puntos='[]'::jsonb where sala_id=p_sala;
     summary:=jsonb_build_object('round',s.ronda_actual,'letter',s.letra,'ended_at',now(),'reason','Tiempo agotado sin respuestas para revisar',
       'players',(select coalesce(jsonb_agg(jsonb_build_object('cedula',j.cedula,'name',j.nombre,'points',0,'potential',0,'lost',0,'detail','[]'::jsonb) order by j.nombre),'[]'::jsonb) from public.stop_jugadores j where j.sala_id=p_sala and j.unido));
     update public.stop_salas set resumen_rondas=resumen_rondas||jsonb_build_array(summary),
       estado=case when ronda_actual<rondas_totales then 'entre_rondas' else 'finalizada' end,
       ganador_cedulas='{}' where id=p_sala returning * into s;
   end if;
 end if;
 return jsonb_build_object(
 'room',jsonb_build_object('id',s.id,'code',s.codigo,'creator',s.creador_cedula,'status',s.estado,'categories',s.categorias,'letter',s.letra,'points_winner',s.puntos_ganador,'stop_at',s.stop_en,'winners',to_jsonb(s.ganador_cedulas),'round',s.ronda_actual,'rounds_total',s.rondas_totales,'time_limit',s.tiempo_limite_segundos,'round_started_at',s.ronda_iniciada_en,'rounds_summary',s.resumen_rondas,'remaining_seconds',case when s.estado='jugando' then greatest(0,ceil(extract(epoch from (s.ronda_iniciada_en+make_interval(secs=>s.tiempo_limite_segundos)-now())))::integer) else 0 end),
 'me',p_ced,
 'players',coalesce((select jsonb_agg(jsonb_build_object('cedula',j.cedula,'name',j.nombre,'joined',j.unido,'points',j.puntos_ronda,'potential',j.puntos_potenciales,'lost',j.puntos_perdidos,'detail',j.detalle_puntos,'session_points',j.puntos_sesion,'session_potential',j.potencial_sesion,'session_lost',j.perdidos_sesion) order by j.unido_en nulls last,j.nombre) from public.stop_jugadores j where j.sala_id=p_sala),'[]'::jsonb),
 'my_answers',(select r.respuestas from public.stop_respuestas r where r.sala_id=p_sala and r.cedula=p_ced),
 'answers',case when s.estado in ('revision','entre_rondas','finalizada') then coalesce((select jsonb_agg(jsonb_build_object('cedula',r.cedula,'name',j.nombre,'answers',r.respuestas) order by j.nombre) from public.stop_respuestas r join public.stop_jugadores j on j.sala_id=r.sala_id and j.cedula=r.cedula where r.sala_id=p_sala),'[]'::jsonb) else '[]'::jsonb end,
 'votes',case when s.estado in ('revision','entre_rondas','finalizada') then coalesce((select jsonb_agg(jsonb_build_object('reviewer',v.revisor_cedula,'author',v.autor_cedula,'category',v.categoria,'valid',v.valida)) from public.stop_votos v where v.sala_id=p_sala),'[]'::jsonb) else '[]'::jsonb end
 );
end; $$;

create or replace function public.stop_votar(p_ced text,p_clave text,p_sala uuid,p_autor text,p_categoria text,p_valida boolean)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare s public.stop_salas%rowtype; expected integer; actual integer; pl record; ans record; yes_n integer; no_n integer; dup_n integer; potential_dup_n integer; score_n integer; potential_n integer; winners text[]:='{}'; winner_ced text; partida uuid; month_key text; detail jsonb; summary jsonb;
begin
 perform public._user(p_ced,p_clave); select * into s from public.stop_salas where id=p_sala for update;
 if s.estado<>'revision' then raise exception 'La revisión ya terminó'; end if;
 if p_autor=p_ced then raise exception 'No puedes revisar tu propia respuesta'; end if;
 if not exists(select 1 from public.stop_jugadores where sala_id=p_sala and cedula=p_ced and unido) then raise exception 'No perteneces a esta sala'; end if;
 if not exists(select 1 from public.stop_respuestas r where r.sala_id=p_sala and r.cedula=p_autor and length(btrim(coalesce(r.respuestas->>p_categoria,'')))>0) then raise exception 'Esta respuesta no existe'; end if;
 insert into public.stop_votos(sala_id,revisor_cedula,autor_cedula,categoria,valida) values(p_sala,p_ced,p_autor,p_categoria,p_valida)
 on conflict(sala_id,revisor_cedula,autor_cedula,categoria) do update set valida=excluded.valida,votada_en=now();
 select coalesce(sum((select count(*) from jsonb_each_text(r.respuestas) e where length(btrim(e.value))>0)),0)*greatest(0,(select count(*)-1 from public.stop_jugadores where sala_id=p_sala and unido)) into expected from public.stop_respuestas r where r.sala_id=p_sala;
 select count(*) into actual from public.stop_votos where sala_id=p_sala;
 if expected>0 and actual>=expected then
  for pl in select cedula from public.stop_jugadores where sala_id=p_sala and unido loop
   score_n:=0; potential_n:=0; detail:='[]'::jsonb;
   for ans in select e.key category,e.value answer from public.stop_respuestas r cross join lateral jsonb_each_text(r.respuestas) e where r.sala_id=p_sala and r.cedula=pl.cedula and length(btrim(e.value))>0 loop
    select count(*) filter(where valida),count(*) filter(where not valida) into yes_n,no_n from public.stop_votos where sala_id=p_sala and autor_cedula=pl.cedula and categoria=ans.category;
    select count(*) into dup_n from public.stop_respuestas r where r.sala_id=p_sala and length(btrim(coalesce(r.respuestas->>ans.category,'')))>0 and lower(regexp_replace(btrim(r.respuestas->>ans.category),'[[:space:]]+',' ','g'))=lower(regexp_replace(btrim(ans.answer),'[[:space:]]+',' ','g')) and (select count(*) filter(where valida) from public.stop_votos v where v.sala_id=p_sala and v.autor_cedula=r.cedula and v.categoria=ans.category)>(select count(*) filter(where not valida) from public.stop_votos v where v.sala_id=p_sala and v.autor_cedula=r.cedula and v.categoria=ans.category);
    select count(*) into potential_dup_n from public.stop_respuestas r where r.sala_id=p_sala and length(btrim(coalesce(r.respuestas->>ans.category,'')))>0 and lower(regexp_replace(btrim(r.respuestas->>ans.category),'[[:space:]]+',' ','g'))=lower(regexp_replace(btrim(ans.answer),'[[:space:]]+',' ','g'));
    potential_n:=potential_n+case when potential_dup_n>1 then 50 else 100 end;
    if yes_n>no_n then
     score_n:=score_n+case when dup_n>1 then 50 else 100 end;
     detail:=detail||jsonb_build_array(jsonb_build_object('category',ans.category,'answer',ans.answer,'valid',true,'points',case when dup_n>1 then 50 else 100 end,'potential',case when potential_dup_n>1 then 50 else 100 end,'reason',case when dup_n>1 then 'Respuesta repetida: vale 50 puntos' else 'Respuesta válida y única: vale 100 puntos' end));
    else
     detail:=detail||jsonb_build_array(jsonb_build_object('category',ans.category,'answer',ans.answer,'valid',false,'points',0,'potential',case when potential_dup_n>1 then 50 else 100 end,'reason','Respuesta rechazada en la revisión'));
    end if;
   end loop;
   update public.stop_jugadores set puntos_ronda=score_n,puntos_potenciales=potential_n,puntos_perdidos=greatest(potential_n-score_n,0),detalle_puntos=detail,
     puntos_sesion=puntos_sesion+score_n,potencial_sesion=potencial_sesion+potential_n,perdidos_sesion=perdidos_sesion+greatest(potential_n-score_n,0)
   where sala_id=p_sala and cedula=pl.cedula;
  end loop;
  select jsonb_build_object('round',s.ronda_actual,'letter',s.letra,'ended_at',now(),
    'players',(select coalesce(jsonb_agg(jsonb_build_object('cedula',j.cedula,'name',j.nombre,'points',j.puntos_ronda,'potential',j.puntos_potenciales,'lost',j.puntos_perdidos,'session_points',j.puntos_sesion,'detail',j.detalle_puntos) order by j.nombre),'[]'::jsonb) from public.stop_jugadores j where j.sala_id=p_sala and j.unido))
    into summary;
  update public.stop_salas set resumen_rondas=resumen_rondas||jsonb_build_array(summary) where id=p_sala;
  if s.ronda_actual<s.rondas_totales then
    update public.stop_salas set estado='entre_rondas' where id=p_sala;
  else
    select coalesce(array_agg(cedula),'{}') into winners from public.stop_jugadores where sala_id=p_sala and unido
      and puntos_sesion=(select max(puntos_sesion) from public.stop_jugadores where sala_id=p_sala and unido)
      and (select max(puntos_sesion) from public.stop_jugadores where sala_id=p_sala and unido)>0;
    if cardinality(winners)>0 and s.puntos_ganador>0 then
      month_key:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
      foreach winner_ced in array winners loop
       insert into public.sala_juegos_partidas(cedula,iniciada_en,finalizada_en,puntaje,puntos_otorgados)
       select winner_ced,s.iniciada_en,now(),least(j.puntos_sesion,500),s.puntos_ganador from public.stop_jugadores j where j.sala_id=p_sala and j.cedula=winner_ced returning id into partida;
       insert into public.sala_juegos_recompensas(cedula,partida_id,mes,puntos) values(winner_ced,partida,month_key,s.puntos_ganador);
      end loop;
    end if;
    update public.stop_salas set estado='finalizada',ganador_cedulas=winners where id=p_sala;
  end if;
 end if;
 return jsonb_build_object('votes_received',actual,'votes_required',expected,'finished',expected>0 and actual>=expected);
end; $$;

create or replace function public.stop_guardar_respuestas(p_ced text,p_clave text,p_sala uuid,p_respuestas jsonb)
returns void language plpgsql security definer set search_path=public,extensions as $$
declare s public.stop_salas%rowtype; cat text;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.stop_salas where id=p_sala for update;
 if s.estado<>'jugando' or s.ronda_iniciada_en + make_interval(secs=>s.tiempo_limite_segundos)<=now() then raise exception 'Se agotó el tiempo de esta ronda'; end if;
 if not exists(select 1 from public.stop_jugadores where sala_id=p_sala and cedula=p_ced and unido) then raise exception 'No perteneces a esta sala'; end if;
 for cat in select jsonb_array_elements_text(s.categorias) loop if not (p_respuestas ? cat) then raise exception 'Falta el campo %',cat; end if; end loop;
 insert into public.stop_respuestas(sala_id,cedula,respuestas,guardada_en) values(p_sala,p_ced,p_respuestas,now())
 on conflict(sala_id,cedula) do update set respuestas=excluded.respuestas,guardada_en=now();
end; $$;

create or replace function public.stop_presionar(p_ced text,p_clave text,p_sala uuid)
returns void language plpgsql security definer set search_path=public,extensions as $$
declare s public.stop_salas%rowtype; r jsonb; cat text;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.stop_salas where id=p_sala for update;
 if s.estado<>'jugando' then raise exception 'La ronda ya terminó'; end if;
 if s.ronda_iniciada_en + make_interval(secs=>s.tiempo_limite_segundos)<=now() then
   update public.stop_salas set estado='revision',stop_en=now() where id=p_sala; return;
 end if;
 select respuestas into r from public.stop_respuestas where sala_id=p_sala and cedula=p_ced;
 if r is null then raise exception 'Completa todos los campos antes de presionar STOP'; end if;
 for cat in select jsonb_array_elements_text(s.categorias) loop if length(btrim(coalesce(r->>cat,'')))=0 then raise exception 'Completa el campo % antes de presionar STOP',cat; end if; end loop;
 update public.stop_salas set estado='revision',stop_en=now() where id=p_sala;
end; $$;

revoke all on function public.stop_configurar_sesion(text,text,uuid,integer,integer) from public;
grant execute on function public.stop_configurar_sesion(text,text,uuid,integer,integer) to anon,authenticated;
