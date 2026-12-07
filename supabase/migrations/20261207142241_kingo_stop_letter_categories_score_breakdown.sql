-- STOP: letra elegida por el creador, catálogo de categorías administrable y desglose de puntaje.
alter table public.stop_config add column if not exists categorias_disponibles jsonb not null default '["Cosa","Objetivo","Adjetivo","Ciudad","País","Nombre","Apellido","Animal","Fruta","Color","Marca","Profesión"]'::jsonb;
alter table public.stop_jugadores add column if not exists puntos_potenciales integer not null default 0, add column if not exists puntos_perdidos integer not null default 0, add column if not exists detalle_puntos jsonb not null default '[]'::jsonb;

create or replace function public.stop_config_juego(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare c public.stop_config%rowtype;
begin perform public._user(p_ced,p_clave); select * into c from public.stop_config where id=true;
return jsonb_build_object('categorias_disponibles',c.categorias_disponibles,'categorias_min',c.categorias_min,'categorias_max',c.categorias_max,'jugadores_max',c.jugadores_max); end; $$;

drop function if exists public.stop_admin_config_guardar(text,integer,integer,integer,integer);
create function public.stop_admin_config_guardar(p_admin text,p_puntos integer,p_min integer,p_max integer,p_jugadores integer,p_categorias text[])
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare c public.stop_config%rowtype; cats text[];
begin
perform public._admin(p_admin);
if p_puntos is null or p_puntos<0 or p_puntos>10000 then raise exception 'Los puntos deben estar entre 0 y 10000'; end if;
if p_min is null or p_max is null or p_min<2 or p_max>20 or p_min>p_max then raise exception 'Define un mínimo y máximo válidos (2 a 20 categorías)'; end if;
if p_jugadores is null or p_jugadores<2 or p_jugadores>30 then raise exception 'El máximo de jugadores debe estar entre 2 y 30'; end if;
select array_agg(x order by ord) into cats from (select distinct on(lower(btrim(v))) btrim(v) x,ord from unnest(coalesce(p_categorias,'{}'::text[])) with ordinality u(v,ord) where length(btrim(v)) between 1 and 35 order by lower(btrim(v)),ord) q;
if coalesce(cardinality(cats),0)<p_max then raise exception 'Debes configurar al menos tantas opciones como el máximo de categorías por partida (%)',p_max; end if;
insert into public.stop_config(id,puntos_ganador,categorias_min,categorias_max,jugadores_max,categorias_disponibles,actualizado_en) values(true,p_puntos,p_min,p_max,p_jugadores,to_jsonb(cats),now())
on conflict(id) do update set puntos_ganador=excluded.puntos_ganador,categorias_min=excluded.categorias_min,categorias_max=excluded.categorias_max,jugadores_max=excluded.jugadores_max,categorias_disponibles=excluded.categorias_disponibles,actualizado_en=now() returning * into c;
return to_jsonb(c); end; $$;

create or replace function public.stop_crear_sala(p_ced text,p_clave text,p_invitados text[],p_categorias text[])
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare cfg public.stop_config%rowtype; sid uuid; code text; nm text; cats text[]; n integer;
begin
perform public._user(p_ced,p_clave);
if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en STOP'; end if;
select * into cfg from public.stop_config where id=true;
select array_agg(distinct btrim(x)) into cats from unnest(coalesce(p_categorias,'{}')) x where length(btrim(x)) between 1 and 35 and btrim(x)=any(array(select jsonb_array_elements_text(cfg.categorias_disponibles)));
n:=coalesce(cardinality(cats),0);
if n<cfg.categorias_min or n>cfg.categorias_max then raise exception 'Selecciona entre % y % categorías disponibles',cfg.categorias_min,cfg.categorias_max; end if;
if coalesce(cardinality(p_invitados),0)+1>cfg.jugadores_max then raise exception 'El máximo permitido es % jugadores',cfg.jugadores_max; end if;
if p_ced=any(coalesce(p_invitados,'{}')) then raise exception 'No puedes invitarte a ti mismo'; end if;
if exists(select 1 from unnest(coalesce(p_invitados,'{}')) x where not exists(select 1 from public.usuarios u where u.cedula=x)) then raise exception 'Una de las personas invitadas no existe'; end if;
select nombre into nm from public.usuarios where cedula=p_ced;
code:=upper(substr(encode(gen_random_bytes(6),'hex'),1,6));
insert into public.stop_salas(codigo,creador_cedula,categorias,puntos_ganador,max_jugadores) values(code,p_ced,to_jsonb(cats),cfg.puntos_ganador,cfg.jugadores_max) returning id into sid;
insert into public.stop_jugadores(sala_id,cedula,nombre,invitado_por,unido,unido_en) values(sid,p_ced,coalesce(nm,p_ced),p_ced,true,now());
insert into public.stop_jugadores(sala_id,cedula,nombre,invitado_por) select sid,u.cedula,coalesce(u.nombre,u.cedula),p_ced from public.usuarios u where u.cedula=any(coalesce(p_invitados,'{}')) and u.cedula<>p_ced on conflict(sala_id,cedula) do nothing;
return jsonb_build_object('id',sid,'codigo',code); end; $$;

drop function if exists public.stop_iniciar(text,text,uuid);
create function public.stop_iniciar(p_ced text,p_clave text,p_sala uuid,p_letra text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare s public.stop_salas%rowtype; n integer; alphabet text:='ABCDEFGHIJKLMNÑOPQRSTUVWXYZ'; letter text;
begin
perform public._user(p_ced,p_clave); select * into s from public.stop_salas where id=p_sala for update;
if s.creador_cedula<>p_ced then raise exception 'Solo el creador puede iniciar la ronda'; end if;
if s.estado<>'lobby' then raise exception 'La partida ya comenzó'; end if;
select count(*) into n from public.stop_jugadores where sala_id=p_sala and unido;
if n<2 then raise exception 'Invita al menos a otra persona antes de iniciar'; end if;
if upper(coalesce(p_letra,'ALEATORIA'))='ALEATORIA' then letter:=substr(alphabet,1+floor(random()*length(alphabet))::integer,1);
else letter:=upper(btrim(p_letra)); if length(letter)<>1 or position(letter in alphabet)=0 then raise exception 'Selecciona una letra válida'; end if; end if;
update public.stop_salas set estado='jugando',letra=letter,iniciada_en=now() where id=p_sala;
return jsonb_build_object('letter',letter); end; $$;

create or replace function public.stop_estado(p_ced text,p_clave text,p_sala uuid)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare s public.stop_salas%rowtype;
begin
perform public._user(p_ced,p_clave); select * into s from public.stop_salas where id=p_sala;
if s.id is null or not exists(select 1 from public.stop_jugadores where sala_id=p_sala and cedula=p_ced and unido) then raise exception 'No perteneces a esta sala'; end if;
return jsonb_build_object(
'room',jsonb_build_object('id',s.id,'code',s.codigo,'creator',s.creador_cedula,'status',s.estado,'categories',s.categorias,'letter',s.letra,'points_winner',s.puntos_ganador,'stop_at',s.stop_en,'winners',to_jsonb(s.ganador_cedulas)),
'me',p_ced,
'players',coalesce((select jsonb_agg(jsonb_build_object('cedula',j.cedula,'name',j.nombre,'joined',j.unido,'points',j.puntos_ronda,'potential',j.puntos_potenciales,'lost',j.puntos_perdidos,'detail',j.detalle_puntos) order by j.unido_en nulls last,j.nombre) from public.stop_jugadores j where j.sala_id=p_sala),'[]'::jsonb),
'my_answers',(select r.respuestas from public.stop_respuestas r where r.sala_id=p_sala and r.cedula=p_ced),
'answers',case when s.estado in ('revision','finalizada') then coalesce((select jsonb_agg(jsonb_build_object('cedula',r.cedula,'name',j.nombre,'answers',r.respuestas) order by j.nombre) from public.stop_respuestas r join public.stop_jugadores j on j.sala_id=r.sala_id and j.cedula=r.cedula where r.sala_id=p_sala),'[]'::jsonb) else '[]'::jsonb end,
'votes',case when s.estado in ('revision','finalizada') then coalesce((select jsonb_agg(jsonb_build_object('reviewer',v.revisor_cedula,'author',v.autor_cedula,'category',v.categoria,'valid',v.valida)) from public.stop_votos v where v.sala_id=p_sala),'[]'::jsonb) else '[]'::jsonb end
); end; $$;

create or replace function public.stop_votar(p_ced text,p_clave text,p_sala uuid,p_autor text,p_categoria text,p_valida boolean)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare s public.stop_salas%rowtype; expected integer; actual integer; pl record; ans record; yes_n integer; no_n integer; dup_n integer; potential_dup_n integer; score_n integer; potential_n integer; winners text[]:='{}'; winner_ced text; partida uuid; month_key text; detail jsonb;
begin
perform public._user(p_ced,p_clave); select * into s from public.stop_salas where id=p_sala for update;
if s.estado<>'revision' then raise exception 'La revisión ya terminó'; end if;
if p_autor=p_ced then raise exception 'No puedes revisar tu propia respuesta'; end if;
if not exists(select 1 from public.stop_jugadores where sala_id=p_sala and cedula=p_ced and unido) then raise exception 'No perteneces a esta sala'; end if;
if not exists(select 1 from public.stop_respuestas r where r.sala_id=p_sala and r.cedula=p_autor and length(btrim(coalesce(r.respuestas->>p_categoria,'')))>0) then raise exception 'Esta respuesta no existe'; end if;
insert into public.stop_votos(sala_id,revisor_cedula,autor_cedula,categoria,valida) values(p_sala,p_ced,p_autor,p_categoria,p_valida) on conflict(sala_id,revisor_cedula,autor_cedula,categoria) do update set valida=excluded.valida,votada_en=now();
select coalesce(sum((select count(*) from jsonb_each_text(r.respuestas) e where length(btrim(e.value))>0)),0)*greatest(0,(select count(*)-1 from public.stop_jugadores where sala_id=p_sala and unido)) into expected from public.stop_respuestas r where r.sala_id=p_sala;
select count(*) into actual from public.stop_votos where sala_id=p_sala;
if expected>0 and actual>=expected then
 for pl in select cedula from public.stop_jugadores where sala_id=p_sala and unido loop
  score_n:=0; potential_n:=0; detail:='[]'::jsonb;
  for ans in select e.key category,e.value answer from public.stop_respuestas r cross join lateral jsonb_each_text(r.respuestas) e where r.sala_id=p_sala and r.cedula=pl.cedula and length(btrim(e.value))>0 loop
   select count(*) filter(where valida),count(*) filter(where not valida) into yes_n,no_n from public.stop_votos where sala_id=p_sala and autor_cedula=pl.cedula and categoria=ans.category;
   select count(*) into dup_n from public.stop_respuestas r where r.sala_id=p_sala and length(btrim(coalesce(r.respuestas->>ans.category,'')))>0 and lower(regexp_replace(btrim(r.respuestas->>ans.category),'\s+',' ','g'))=lower(regexp_replace(btrim(ans.answer),'\s+',' ','g')) and (select count(*) filter(where valida) from public.stop_votos v where v.sala_id=p_sala and v.autor_cedula=r.cedula and v.categoria=ans.category)>(select count(*) filter(where not valida) from public.stop_votos v where v.sala_id=p_sala and v.autor_cedula=r.cedula and v.categoria=ans.category);
   select count(*) into potential_dup_n from public.stop_respuestas r where r.sala_id=p_sala and length(btrim(coalesce(r.respuestas->>ans.category,'')))>0 and lower(regexp_replace(btrim(r.respuestas->>ans.category),'\s+',' ','g'))=lower(regexp_replace(btrim(ans.answer),'\s+',' ','g'));
   potential_n:=potential_n+case when potential_dup_n>1 then 50 else 100 end;
   if yes_n>no_n then
    score_n:=score_n+case when dup_n>1 then 50 else 100 end;
    detail:=detail||jsonb_build_array(jsonb_build_object('category',ans.category,'answer',ans.answer,'valid',true,'points',case when dup_n>1 then 50 else 100 end,'potential',case when potential_dup_n>1 then 50 else 100 end,'reason',case when dup_n>1 then 'Respuesta repetida: vale 50 puntos' else 'Respuesta válida y única: vale 100 puntos' end));
   else
    detail:=detail||jsonb_build_array(jsonb_build_object('category',ans.category,'answer',ans.answer,'valid',false,'points',0,'potential',case when potential_dup_n>1 then 50 else 100 end,'reason','Respuesta rechazada en la revisión'));
   end if;
  end loop;
  update public.stop_jugadores set puntos_ronda=score_n,puntos_potenciales=potential_n,puntos_perdidos=greatest(potential_n-score_n,0),detalle_puntos=detail where sala_id=p_sala and cedula=pl.cedula;
 end loop;
 select max(puntos_ronda) into score_n from public.stop_jugadores where sala_id=p_sala and unido;
 select coalesce(array_agg(cedula),'{}') into winners from public.stop_jugadores where sala_id=p_sala and unido and puntos_ronda=score_n and score_n>0;
 if cardinality(winners)>0 and s.puntos_ganador>0 then
  month_key:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
  foreach winner_ced in array winners loop
   insert into public.sala_juegos_partidas(cedula,iniciada_en,finalizada_en,puntaje,puntos_otorgados) select winner_ced,s.iniciada_en,now(),least(j.puntos_ronda,500),s.puntos_ganador from public.stop_jugadores j where j.sala_id=p_sala and j.cedula=winner_ced returning id into partida;
   insert into public.sala_juegos_recompensas(cedula,partida_id,mes,puntos) values(winner_ced,partida,month_key,s.puntos_ganador);
  end loop;
 end if;
 update public.stop_salas set estado='finalizada',ganador_cedulas=winners where id=p_sala;
end if;
return jsonb_build_object('votes_received',actual,'votes_required',expected,'finished',expected>0 and actual>=expected); end; $$;

revoke all on function public.stop_config_juego(text,text),public.stop_admin_config_guardar(text,integer,integer,integer,integer,text[]),public.stop_iniciar(text,text,uuid,text) from public;
grant execute on function public.stop_config_juego(text,text),public.stop_admin_config_guardar(text,integer,integer,integer,integer,text[]),public.stop_iniciar(text,text,uuid,text) to anon,authenticated;