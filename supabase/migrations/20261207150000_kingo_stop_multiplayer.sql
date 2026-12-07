-- KINGO STOP: salas privadas, una ronda por partida y revisión comunitaria.
create table if not exists public.stop_config (
 id boolean primary key default true check(id),
 puntos_ganador integer not null default 20 check(puntos_ganador between 0 and 10000),
 categorias_min integer not null default 4 check(categorias_min between 2 and 20),
 categorias_max integer not null default 10 check(categorias_max between 2 and 20),
 jugadores_max integer not null default 12 check(jugadores_max between 2 and 30),
 actualizado_en timestamptz not null default now(),
 check(categorias_min<=categorias_max)
);
insert into public.stop_config(id) values(true) on conflict(id) do nothing;
create table if not exists public.stop_salas (
 id uuid primary key default gen_random_uuid(), codigo text not null unique,
 creador_cedula text not null references public.usuarios(cedula) on delete cascade,
 categorias jsonb not null, letra text,
 estado text not null default 'lobby' check(estado in ('lobby','jugando','revision','finalizada')),
 puntos_ganador integer not null, max_jugadores integer not null,
 creada_en timestamptz not null default now(), iniciada_en timestamptz, stop_en timestamptz,
 ganador_cedulas text[] not null default '{}'
);
create index if not exists stop_salas_codigo_idx on public.stop_salas(codigo);
create table if not exists public.stop_jugadores (
 sala_id uuid not null references public.stop_salas(id) on delete cascade,
 cedula text not null references public.usuarios(cedula) on delete cascade,
 nombre text not null, invitado_por text, unido boolean not null default false,
 unido_en timestamptz, puntos_ronda integer not null default 0,
 primary key(sala_id,cedula)
);
create table if not exists public.stop_respuestas (
 sala_id uuid not null references public.stop_salas(id) on delete cascade,
 cedula text not null, respuestas jsonb not null default '{}'::jsonb,
 guardada_en timestamptz not null default now(), primary key(sala_id,cedula),
 foreign key(sala_id,cedula) references public.stop_jugadores(sala_id,cedula) on delete cascade
);
create table if not exists public.stop_votos (
 sala_id uuid not null references public.stop_salas(id) on delete cascade,
 revisor_cedula text not null, autor_cedula text not null, categoria text not null,
 valida boolean not null, votada_en timestamptz not null default now(),
 primary key(sala_id,revisor_cedula,autor_cedula,categoria),
 foreign key(sala_id,revisor_cedula) references public.stop_jugadores(sala_id,cedula) on delete cascade,
 foreign key(sala_id,autor_cedula) references public.stop_jugadores(sala_id,cedula) on delete cascade,
 check(revisor_cedula<>autor_cedula)
);
alter table public.stop_config enable row level security;
alter table public.stop_salas enable row level security;
alter table public.stop_jugadores enable row level security;
alter table public.stop_respuestas enable row level security;
alter table public.stop_votos enable row level security;
revoke all on public.stop_config,public.stop_salas,public.stop_jugadores,public.stop_respuestas,public.stop_votos from anon,authenticated;

create or replace function public.stop_admin_config(p_admin text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare c public.stop_config%rowtype;
begin perform public._admin(p_admin); select * into c from public.stop_config where id=true; return to_jsonb(c); end; $$;

create or replace function public.stop_admin_config_guardar(p_admin text,p_puntos integer,p_min integer,p_max integer,p_jugadores integer)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare c public.stop_config%rowtype;
begin
 perform public._admin(p_admin);
 if p_puntos is null or p_puntos<0 or p_puntos>10000 then raise exception 'Los puntos deben estar entre 0 y 10000'; end if;
 if p_min is null or p_max is null or p_min<2 or p_max>20 or p_min>p_max then raise exception 'Define un mínimo y máximo válidos (2 a 20 categorías)'; end if;
 if p_jugadores is null or p_jugadores<2 or p_jugadores>30 then raise exception 'El máximo de jugadores debe estar entre 2 y 30'; end if;
 insert into public.stop_config(id,puntos_ganador,categorias_min,categorias_max,jugadores_max,actualizado_en)
 values(true,p_puntos,p_min,p_max,p_jugadores,now())
 on conflict(id) do update set puntos_ganador=excluded.puntos_ganador,categorias_min=excluded.categorias_min,categorias_max=excluded.categorias_max,jugadores_max=excluded.jugadores_max,actualizado_en=now()
 returning * into c;
 return to_jsonb(c);
end; $$;

create or replace function public.stop_crear_sala(p_ced text,p_clave text,p_invitados text[],p_categorias text[])
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare cfg public.stop_config%rowtype; sid uuid; code text; nm text; cats text[]; n integer;
begin
 perform public._user(p_ced,p_clave);
 if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en STOP'; end if;
 select * into cfg from public.stop_config where id=true;
 select array_agg(distinct btrim(x)) into cats from unnest(coalesce(p_categorias,'{}')) x where length(btrim(x)) between 1 and 35;
 n:=coalesce(cardinality(cats),0);
 if n<cfg.categorias_min or n>cfg.categorias_max then raise exception 'Selecciona entre % y % categorías',cfg.categorias_min,cfg.categorias_max; end if;
 if coalesce(cardinality(p_invitados),0)+1>cfg.jugadores_max then raise exception 'El máximo permitido es % jugadores',cfg.jugadores_max; end if;
 if p_ced=any(coalesce(p_invitados,'{}')) then raise exception 'No puedes invitarte a ti mismo'; end if;
 if exists(select 1 from unnest(coalesce(p_invitados,'{}')) x where not exists(select 1 from public.usuarios u where u.cedula=x)) then raise exception 'Una de las personas invitadas no existe'; end if;
 select nombre into nm from public.usuarios where cedula=p_ced;
 code:=upper(substr(encode(gen_random_bytes(6),'hex'),1,6));
 insert into public.stop_salas(codigo,creador_cedula,categorias,puntos_ganador,max_jugadores)
 values(code,p_ced,to_jsonb(cats),cfg.puntos_ganador,cfg.jugadores_max) returning id into sid;
 insert into public.stop_jugadores(sala_id,cedula,nombre,invitado_por,unido,unido_en)
 values(sid,p_ced,coalesce(nm,p_ced),p_ced,true,now());
 insert into public.stop_jugadores(sala_id,cedula,nombre,invitado_por)
 select sid,u.cedula,coalesce(u.nombre,u.cedula),p_ced from public.usuarios u where u.cedula=any(coalesce(p_invitados,'{}')) and u.cedula<>p_ced
 on conflict(sala_id,cedula) do nothing;
 return jsonb_build_object('id',sid,'codigo',code);
end; $$;

create or replace function public.stop_listar_invitaciones(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
begin
 perform public._user(p_ced,p_clave);
 return coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'codigo',s.codigo,'creador',j.nombre,'categorias',s.categorias,'estado',s.estado,'creada_en',s.creada_en) order by s.creada_en desc)
 from public.stop_jugadores mine join public.stop_salas s on s.id=mine.sala_id join public.stop_jugadores j on j.sala_id=s.id and j.cedula=s.creador_cedula
 where mine.cedula=p_ced and not mine.unido and s.estado='lobby'),'[]'::jsonb);
end; $$;

create or replace function public.stop_buscar_codigo(p_ced text,p_clave text,p_codigo text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare s public.stop_salas%rowtype; nm text;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.stop_salas where codigo=upper(btrim(p_codigo)) and estado='lobby' for update;
 if s.id is null then raise exception 'No encontramos una sala abierta con ese código'; end if;
 select nombre into nm from public.usuarios where cedula=p_ced;
 insert into public.stop_jugadores(sala_id,cedula,nombre,invitado_por) values(s.id,p_ced,coalesce(nm,p_ced),s.creador_cedula) on conflict(sala_id,cedula) do nothing;
 return jsonb_build_object('id',s.id);
end; $$;

create or replace function public.stop_unirse_sala(p_ced text,p_clave text,p_sala uuid)
returns void language plpgsql security definer set search_path=public,extensions as $$
declare s public.stop_salas%rowtype; n integer;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.stop_salas where id=p_sala for update;
 if s.id is null or s.estado<>'lobby' then raise exception 'La sala ya no está disponible'; end if;
 update public.stop_jugadores set unido=true,unido_en=now() where sala_id=p_sala and cedula=p_ced;
 if not found then raise exception 'No tienes invitación para esta sala'; end if;
 select count(*) into n from public.stop_jugadores where sala_id=p_sala and unido;
 if n>s.max_jugadores then raise exception 'La sala alcanzó su máximo de participantes'; end if;
end; $$;

create or replace function public.stop_iniciar(p_ced text,p_clave text,p_sala uuid)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare s public.stop_salas%rowtype; n integer; alphabet text:='ABCDEFGHJKLMNÑOPQRSTUVWXYZ'; letter text;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.stop_salas where id=p_sala for update;
 if s.creador_cedula<>p_ced then raise exception 'Solo el creador puede iniciar la ronda'; end if;
 if s.estado<>'lobby' then raise exception 'La partida ya comenzó'; end if;
 select count(*) into n from public.stop_jugadores where sala_id=p_sala and unido;
 if n<2 then raise exception 'Invita al menos a otra persona antes de iniciar'; end if;
 letter:=substr(alphabet,1+floor(random()*length(alphabet))::integer,1);
 update public.stop_salas set estado='jugando',letra=letter,iniciada_en=now() where id=p_sala;
 return jsonb_build_object('letter',letter);
end; $$;

create or replace function public.stop_estado(p_ced text,p_clave text,p_sala uuid)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare s public.stop_salas%rowtype;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.stop_salas where id=p_sala;
 if s.id is null or not exists(select 1 from public.stop_jugadores where sala_id=p_sala and cedula=p_ced and unido) then raise exception 'No perteneces a esta sala'; end if;
 return jsonb_build_object(
 'room',jsonb_build_object('id',s.id,'code',s.codigo,'creator',s.creador_cedula,'status',s.estado,'categories',s.categorias,'letter',s.letra,'points_winner',s.puntos_ganador,'stop_at',s.stop_en,'winners',to_jsonb(s.ganador_cedulas)),
 'me',p_ced,
 'players',coalesce((select jsonb_agg(jsonb_build_object('cedula',j.cedula,'name',j.nombre,'joined',j.unido,'points',j.puntos_ronda) order by j.unido_en nulls last,j.nombre) from public.stop_jugadores j where j.sala_id=p_sala),'[]'::jsonb),
 'my_answers',(select r.respuestas from public.stop_respuestas r where r.sala_id=p_sala and r.cedula=p_ced),
 'answers',case when s.estado in ('revision','finalizada') then coalesce((select jsonb_agg(jsonb_build_object('cedula',r.cedula,'name',j.nombre,'answers',r.respuestas) order by j.nombre) from public.stop_respuestas r join public.stop_jugadores j on j.sala_id=r.sala_id and j.cedula=r.cedula where r.sala_id=p_sala),'[]'::jsonb) else '[]'::jsonb end,
 'votes',case when s.estado in ('revision','finalizada') then coalesce((select jsonb_agg(jsonb_build_object('reviewer',v.revisor_cedula,'author',v.autor_cedula,'category',v.categoria,'valid',v.valida) from public.stop_votos v where v.sala_id=p_sala),'[]'::jsonb) else '[]'::jsonb end
 );
end; $$;

create or replace function public.stop_guardar_respuestas(p_ced text,p_clave text,p_sala uuid,p_respuestas jsonb)
returns void language plpgsql security definer set search_path=public,extensions as $$
declare s public.stop_salas%rowtype; cat text;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.stop_salas where id=p_sala for update;
 if s.estado<>'jugando' or not exists(select 1 from public.stop_jugadores where sala_id=p_sala and cedula=p_ced and unido) then raise exception 'La ronda ya no recibe respuestas'; end if;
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
 select respuestas into r from public.stop_respuestas where sala_id=p_sala and cedula=p_ced;
 if r is null then raise exception 'Completa todos los campos antes de presionar STOP'; end if;
 for cat in select jsonb_array_elements_text(s.categorias) loop if length(btrim(coalesce(r->>cat,'')))=0 then raise exception 'Completa el campo % antes de presionar STOP',cat; end if; end loop;
 update public.stop_salas set estado='revision',stop_en=now() where id=p_sala;
end; $$;

create or replace function public.stop_votar(p_ced text,p_clave text,p_sala uuid,p_autor text,p_categoria text,p_valida boolean)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare s public.stop_salas%rowtype; expected integer; actual integer; pl record; ans record; yes_n integer; no_n integer; dup_n integer; score_n integer; high_n integer; winners text[]:='{}'; winner_ced text; partida uuid; month_key text;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.stop_salas where id=p_sala for update;
 if s.estado<>'revision' then raise exception 'La revisión ya terminó'; end if;
 if p_autor=p_ced then raise exception 'No puedes revisar tu propia respuesta'; end if;
 if not exists(select 1 from public.stop_jugadores where sala_id=p_sala and cedula=p_ced and unido) then raise exception 'No perteneces a esta sala'; end if;
 if not exists(select 1 from public.stop_respuestas r where r.sala_id=p_sala and r.cedula=p_autor and length(btrim(coalesce(r.respuestas->>p_categoria,'')))>0) then raise exception 'Esta respuesta no existe'; end if;
 insert into public.stop_votos(sala_id,revisor_cedula,autor_cedula,categoria,valida) values(p_sala,p_ced,p_autor,p_categoria,p_valida)
 on conflict(sala_id,revisor_cedula,autor_cedula,categoria) do update set valida=excluded.valida,votada_en=now();
 select coalesce(sum((select count(*) from jsonb_each_text(r.respuestas) e where length(btrim(e.value))>0)),0) * greatest(0,(select count(*)-1 from public.stop_jugadores where sala_id=p_sala and unido))
 into expected from public.stop_respuestas r where r.sala_id=p_sala;
 select count(*) into actual from public.stop_votos where sala_id=p_sala;
 if expected>0 and actual>=expected then
  for pl in select cedula from public.stop_jugadores where sala_id=p_sala and unido loop
   score_n:=0;
   for ans in select e.key category,e.value answer from public.stop_respuestas r cross join lateral jsonb_each_text(r.respuestas) e where r.sala_id=p_sala and r.cedula=pl.cedula and length(btrim(e.value))>0 loop
    select count(*) filter(where valida),count(*) filter(where not valida) into yes_n,no_n from public.stop_votos where sala_id=p_sala and autor_cedula=pl.cedula and categoria=ans.category;
    if yes_n>no_n then
     select count(*) into dup_n from public.stop_respuestas r
     where r.sala_id=p_sala and length(btrim(coalesce(r.respuestas->>ans.category,'')))>0
       and lower(regexp_replace(btrim(r.respuestas->>ans.category),'\s+',' ','g'))=lower(regexp_replace(btrim(ans.answer),'\s+',' ','g'))
       and (select count(*) filter(where valida) from public.stop_votos v where v.sala_id=p_sala and v.autor_cedula=r.cedula and v.categoria=ans.category) >
           (select count(*) filter(where not valida) from public.stop_votos v where v.sala_id=p_sala and v.autor_cedula=r.cedula and v.categoria=ans.category);
     score_n:=score_n+case when dup_n>1 then 50 else 100 end;
    end if;
   end loop;
   update public.stop_jugadores set puntos_ronda=score_n where sala_id=p_sala and cedula=pl.cedula;
  end loop;
  select max(puntos_ronda) into high_n from public.stop_jugadores where sala_id=p_sala and unido;
  select coalesce(array_agg(cedula),'{}') into winners from public.stop_jugadores where sala_id=p_sala and unido and puntos_ronda=high_n and high_n>0;
  if cardinality(winners)>0 and s.puntos_ganador>0 then
   month_key:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
   foreach winner_ced in array winners loop
    insert into public.sala_juegos_partidas(cedula,iniciada_en,finalizada_en,puntaje,puntos_otorgados) values(winner_ced,s.iniciada_en,now(),least(high_n,500),s.puntos_ganador) returning id into partida;
    insert into public.sala_juegos_recompensas(cedula,partida_id,mes,puntos) values(winner_ced,partida,month_key,s.puntos_ganador);
   end loop;
  end if;
  update public.stop_salas set estado='finalizada',ganador_cedulas=winners where id=p_sala;
 end if;
 return jsonb_build_object('votes_received',actual,'votes_required',expected,'finished',expected>0 and actual>=expected);
end; $$;

do $$ begin
 if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='stop_salas') then alter publication supabase_realtime add table public.stop_salas; end if;
end $$;
revoke all on function public.stop_admin_config(text),public.stop_admin_config_guardar(text,integer,integer,integer,integer),public.stop_crear_sala(text,text,text[],text[]),public.stop_listar_invitaciones(text,text),public.stop_buscar_codigo(text,text,text),public.stop_unirse_sala(text,text,uuid),public.stop_iniciar(text,text,uuid),public.stop_estado(text,text,uuid),public.stop_guardar_respuestas(text,text,uuid,jsonb),public.stop_presionar(text,text,uuid),public.stop_votar(text,text,uuid,text,text,boolean) from public;
grant execute on function public.stop_admin_config(text),public.stop_admin_config_guardar(text,integer,integer,integer,integer),public.stop_crear_sala(text,text,text[],text[]),public.stop_listar_invitaciones(text,text),public.stop_buscar_codigo(text,text,text),public.stop_unirse_sala(text,text,uuid),public.stop_iniciar(text,text,uuid),public.stop_estado(text,text,uuid),public.stop_guardar_respuestas(text,text,uuid,jsonb),public.stop_presionar(text,text,uuid),public.stop_votar(text,text,uuid,text,text,boolean) to anon,authenticated;
