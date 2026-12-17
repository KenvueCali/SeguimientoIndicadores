-- Papa Caliente: independent multiplayer game. All state transitions are server-authoritative.
create extension if not exists pgcrypto;

create table if not exists public.papa_caliente_config (
  id boolean primary key default true check (id),
  max_jugadores integer not null default 10 check (max_jugadores between 2 and 100),
  tiempos_segundos integer[] not null default array[15,12,10,8,6,5],
  premios integer[] not null default array[100,50,25],
  actualizado_en timestamptz not null default now()
);

insert into public.papa_caliente_config(id) values(true) on conflict(id) do nothing;

create table if not exists public.papa_caliente_categorias (
  clave text primary key,
  nombre text not null,
  tipo text not null default 'oficial' check (tipo in ('oficial','personalizada')),
  creada_por text,
  activa boolean not null default true,
  creada_en timestamptz not null default now()
);

create table if not exists public.papa_caliente_diccionario (
  categoria text not null references public.papa_caliente_categorias(clave) on delete cascade,
  palabra text not null,
  palabra_normalizada text not null,
  creada_por text,
  creada_en timestamptz not null default now(),
  primary key(categoria,palabra_normalizada)
);

insert into public.papa_caliente_categorias(clave,nombre) values
 ('animales','Animales'),('comidas','Comidas'),('paises','Países'),('deportes','Deportes')
on conflict(clave) do nothing;

insert into public.papa_caliente_diccionario(categoria,palabra,palabra_normalizada) values
 ('animales','abeja','abeja'),('animales','águila','aguila'),('animales','ballena','ballena'),('animales','burro','burro'),('animales','caballo','caballo'),('animales','cangrejo','cangrejo'),('animales','cebra','cebra'),('animales','conejo','conejo'),('animales','delfín','delfin'),('animales','elefante','elefante'),('animales','gallina','gallina'),('animales','gato','gato'),('animales','jirafa','jirafa'),('animales','león','leon'),('animales','lobo','lobo'),('animales','mariposa','mariposa'),('animales','mono','mono'),('animales','oso','oso'),('animales','perro','perro'),('animales','tigre','tigre'),
 ('comidas','arepa','arepa'),('comidas','arroz','arroz'),('comidas','bandeja','bandeja'),('comidas','carne','carne'),('comidas','ceviche','ceviche'),('comidas','empanada','empanada'),('comidas','frijoles','frijoles'),('comidas','hamburguesa','hamburguesa'),('comidas','lasaña','lasana'),('comidas','lentejas','lentejas'),('comidas','mazorca','mazorca'),('comidas','naranja','naranja'),('comidas','pizza','pizza'),('comidas','queso','queso'),('comidas','sopa','sopa'),('comidas','tamal','tamal'),('comidas','yuca','yuca'),
 ('paises','argentina','argentina'),('paises','brasil','brasil'),('paises','canada','canada'),('paises','chile','chile'),('paises','colombia','colombia'),('paises','cuba','cuba'),('paises','ecuador','ecuador'),('paises','españa','espana'),('paises','francia','francia'),('paises','italia','italia'),('paises','japon','japon'),('paises','mexico','mexico'),('paises','peru','peru'),('paises','portugal','portugal'),('paises','uruguay','uruguay'),
 ('deportes','ajedrez','ajedrez'),('deportes','atletismo','atletismo'),('deportes','baloncesto','baloncesto'),('deportes','béisbol','beisbol'),('deportes','ciclismo','ciclismo'),('deportes','fútbol','futbol'),('deportes','golf','golf'),('deportes','natación','natacion'),('deportes','patinaje','patinaje'),('deportes','tenis','tenis'),('deportes','voleibol','voleibol')
on conflict(categoria,palabra_normalizada) do nothing;

create table if not exists public.papa_caliente_salas (
 id uuid primary key default gen_random_uuid(),
 codigo text not null unique,
 anfitrion_cedula text not null,
 estado text not null default 'lobby' check(estado in ('lobby','jugando','finalizada')),
 categorias text[] not null,
 modo_aleatorio boolean not null default false,
 max_jugadores integer not null,
 letra text,
 ronda integer not null default 0,
 jugador_actual text,
 turno_inicia_en timestamptz,
 turno_vence_en timestamptz,
 tiempo_actual integer,
 premios_snapshot integer[] not null,
 tiempos_snapshot integer[] not null,
 creada_en timestamptz not null default now(),
 finalizada_en timestamptz
);

create table if not exists public.papa_caliente_jugadores (
 sala_id uuid not null references public.papa_caliente_salas(id) on delete cascade,
 cedula text not null,
 nombre text not null,
 estado text not null default 'activo' check(estado in ('activo','eliminado')),
 unido_en timestamptz not null default now(),
 eliminado_en timestamptz,
 posicion integer,
 primary key(sala_id,cedula)
);

create table if not exists public.papa_caliente_turnos (
 id bigint generated always as identity primary key,
 sala_id uuid not null references public.papa_caliente_salas(id) on delete cascade,
 ronda integer not null,
 jugador_cedula text not null,
 categoria text not null,
 letra text not null,
 segundos integer not null,
 inicia_en timestamptz not null,
 vence_en timestamptz not null,
 respondido_en timestamptz,
 palabra text,
 palabra_normalizada text,
 estado text not null default 'activo' check(estado in ('activo','respondido','expirado','cancelado')),
 unique(sala_id,ronda)
);

create table if not exists public.papa_caliente_respuestas (
 id bigint generated always as identity primary key,
 sala_id uuid not null references public.papa_caliente_salas(id) on delete cascade,
 turno_id bigint not null references public.papa_caliente_turnos(id) on delete cascade,
 cedula text not null,
 categoria text not null,
 letra text not null,
 palabra text not null,
 palabra_normalizada text not null,
 creada_en timestamptz not null default now(),
 unique(sala_id,palabra_normalizada)
);

create table if not exists public.papa_caliente_resultados (
 sala_id uuid not null references public.papa_caliente_salas(id) on delete cascade,
 cedula text not null,
 nombre text not null,
 posicion integer not null,
 puntos integer not null default 0,
 acreditado_en timestamptz not null default now(),
 primary key(sala_id,cedula),
 unique(sala_id,posicion)
);

create index if not exists papa_caliente_salas_codigo_idx on public.papa_caliente_salas(codigo);
create index if not exists papa_caliente_jugadores_activos_idx on public.papa_caliente_jugadores(sala_id,estado);
create index if not exists papa_caliente_turnos_sala_idx on public.papa_caliente_turnos(sala_id,ronda desc);

alter table public.papa_caliente_config enable row level security;
alter table public.papa_caliente_categorias enable row level security;
alter table public.papa_caliente_diccionario enable row level security;
alter table public.papa_caliente_salas enable row level security;
alter table public.papa_caliente_jugadores enable row level security;
alter table public.papa_caliente_turnos enable row level security;
alter table public.papa_caliente_respuestas enable row level security;
alter table public.papa_caliente_resultados enable row level security;

revoke all on public.papa_caliente_config, public.papa_caliente_categorias, public.papa_caliente_diccionario,
 public.papa_caliente_salas, public.papa_caliente_jugadores, public.papa_caliente_turnos,
 public.papa_caliente_respuestas, public.papa_caliente_resultados from anon, authenticated;

create or replace function public.papa_caliente__normaliza(p_text text)
returns text language sql immutable parallel safe
set search_path to 'public'
as $$
 select regexp_replace(translate(lower(btrim(coalesce(p_text,''))),'áéíóúüñ','aeiouun'),'[^a-z0-9]','','g');
$$;

create or replace function public.papa_caliente__finalizar(p_sala uuid)
returns void language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; r record; v_pos integer:=0; v_pts integer;
begin
 select * into s from public.papa_caliente_salas where id=p_sala for update;
 if not found or s.estado='finalizada' then return; end if;
 update public.papa_caliente_salas set estado='finalizada',finalizada_en=now(),jugador_actual=null,turno_vence_en=null where id=p_sala;
 for r in
  select j.cedula,j.nombre,j.estado,j.eliminado_en
  from public.papa_caliente_jugadores j where j.sala_id=p_sala
  order by case when j.estado='activo' then 0 else 1 end, j.eliminado_en desc nulls first, j.unido_en
 loop
  v_pos:=v_pos+1; v_pts:=coalesce(s.premios_snapshot[v_pos],0);
  insert into public.papa_caliente_resultados(sala_id,cedula,nombre,posicion,puntos)
  values(p_sala,r.cedula,r.nombre,v_pos,v_pts)
  on conflict(sala_id,cedula) do nothing;
  if v_pts>0 and not exists(select 1 from public.papa_caliente_resultados where sala_id=p_sala and cedula=r.cedula and acreditado_en < now() - interval '1 second') then
   if not exists(select 1 from public.ajustes_puntos_admin where cedula=r.cedula and categoria='sala_juegos' and motivo='Papa Caliente · Sala '||s.codigo) then
    insert into public.ajustes_puntos_admin(cedula,categoria,puntos,motivo,mes,creado_por)
    values(r.cedula,'sala_juegos',v_pts,'Papa Caliente · Sala '||s.codigo,to_char(now() at time zone 'America/Bogota','YYYY-MM'),'KINGO');
   end if;
  end if;
  update public.papa_caliente_jugadores set posicion=v_pos where sala_id=p_sala and cedula=r.cedula;
 end loop;
end;
$$;

create or replace function public.papa_caliente_admin_estado(p_admin text)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare c public.papa_caliente_config%rowtype;
begin
 perform public._admin(p_admin);
 select * into c from public.papa_caliente_config where id=true;
 return jsonb_build_object('max_jugadores',c.max_jugadores,'tiempos',c.tiempos_segundos,'premios',c.premios,
  'categorias',(select coalesce(jsonb_agg(jsonb_build_object('clave',x.clave,'nombre',x.nombre,'tipo',x.tipo,'activa',x.activa,'palabras',(select count(*) from public.papa_caliente_diccionario d where d.categoria=x.clave)) order by x.nombre),'[]'::jsonb) from public.papa_caliente_categorias x));
end;
$$;

create or replace function public.papa_caliente_admin_guardar(p_admin text,p_max integer,p_tiempos integer[],p_premios integer[])
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
begin
 perform public._admin(p_admin);
 if p_max is null or p_max<2 or p_max>100 then raise exception 'El máximo debe estar entre 2 y 100 jugadores'; end if;
 if coalesce(array_length(p_tiempos,1),0)<1 or array_length(p_tiempos,1)>20 or exists(select 1 from unnest(p_tiempos) t where t<3 or t>120) then raise exception 'Configura entre 1 y 20 tiempos, de 3 a 120 segundos'; end if;
 if coalesce(array_length(p_premios,1),0)<>3 or exists(select 1 from unnest(p_premios) p where p<0 or p>100000) then raise exception 'Configura exactamente tres premios entre 0 y 100.000 puntos'; end if;
 update public.papa_caliente_config set max_jugadores=p_max,tiempos_segundos=p_tiempos,premios=p_premios,actualizado_en=now() where id=true;
 return jsonb_build_object('guardado',true,'max_jugadores',p_max,'tiempos',p_tiempos,'premios',p_premios);
end;
$$;

create or replace function public.papa_caliente_admin_categoria_guardar(p_admin text,p_nombre text,p_palabras text[])
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare k text:=public.papa_caliente__normaliza(p_nombre); w text; n integer:=0;
begin
 perform public._admin(p_admin);
 if length(btrim(coalesce(p_nombre,'')))<2 or length(p_nombre)>50 then raise exception 'Nombre de categoría no válido'; end if;
 if coalesce(array_length(p_palabras,1),0)<1 or array_length(p_palabras,1)>2000 then raise exception 'Agrega entre 1 y 2.000 palabras al diccionario'; end if;
 insert into public.papa_caliente_categorias(clave,nombre,tipo,creada_por) values(k,btrim(p_nombre),'personalizada','ADMIN')
 on conflict(clave) do update set nombre=excluded.nombre,activa=true;
 foreach w in array p_palabras loop
  if length(btrim(w)) between 2 and 50 then
   insert into public.papa_caliente_diccionario(categoria,palabra,palabra_normalizada,creada_por)
   values(k,btrim(w),public.papa_caliente__normaliza(w),'ADMIN')
   on conflict(categoria,palabra_normalizada) do nothing;
   n:=n+1;
  end if;
 end loop;
 return jsonb_build_object('clave',k,'palabras_procesadas',n);
end;
$$;

create or replace function public.papa_caliente_crear_sala(p_ced text,p_clave text,p_categorias text[],p_aleatoria boolean default false)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare v_max integer; v_code text; v_id uuid; v_name text; v_cats text[];
begin
 perform public._user(p_ced,p_clave);
 select max_jugadores into v_max from public.papa_caliente_config where id=true;
 if coalesce(array_length(p_categorias,1),0)<1 then raise exception 'Selecciona al menos una categoría'; end if;
 select array_agg(clave order by clave) into v_cats from public.papa_caliente_categorias where activa and clave=any(p_categorias);
 if coalesce(array_length(v_cats,1),0)<>coalesce(array_length(p_categorias,1),0) then raise exception 'Una o más categorías no están disponibles'; end if;
 select nombre into v_name from public.usuarios where cedula=p_ced;
 loop
  v_code:=upper(substr(encode(gen_random_bytes(5),'hex'),1,6));
  exit when not exists(select 1 from public.papa_caliente_salas where codigo=v_code and estado<>'finalizada');
 end loop;
 insert into public.papa_caliente_salas(codigo,anfitrion_cedula,categorias,modo_aleatorio,max_jugadores,premios_snapshot,tiempos_snapshot)
 select v_code,p_ced,v_cats,coalesce(p_aleatoria,false),v_max,premios,tiempos_segundos from public.papa_caliente_config where id=true
 returning id into v_id;
 insert into public.papa_caliente_jugadores(sala_id,cedula,nombre) values(v_id,p_ced,coalesce(v_name,p_ced));
 return jsonb_build_object('id',v_id,'codigo',v_code,'max_jugadores',v_max);
end;
$$;

create or replace function public.papa_caliente_unirse_sala(p_ced text,p_clave text,p_codigo text)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; v_name text; v_count integer;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.papa_caliente_salas where codigo=upper(btrim(p_codigo)) and estado='lobby' for update;
 if not found then raise exception 'No existe una sala abierta con ese código'; end if;
 select count(*) into v_count from public.papa_caliente_jugadores where sala_id=s.id;
 if v_count>=s.max_jugadores and not exists(select 1 from public.papa_caliente_jugadores where sala_id=s.id and cedula=p_ced) then raise exception 'La sala alcanzó su máximo de jugadores'; end if;
 select nombre into v_name from public.usuarios where cedula=p_ced;
 insert into public.papa_caliente_jugadores(sala_id,cedula,nombre) values(s.id,p_ced,coalesce(v_name,p_ced))
 on conflict(sala_id,cedula) do update set estado='activo',eliminado_en=null;
 return jsonb_build_object('id',s.id,'codigo',s.codigo);
end;
$$;

create or replace function public.papa_caliente_iniciar(p_ced text,p_clave text,p_sala uuid)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; p record; v_letter text; v_cat text; v_sec integer;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.papa_caliente_salas where id=p_sala for update;
 if not found or s.anfitrion_cedula<>p_ced then raise exception 'Solo el anfitrión puede iniciar la partida'; end if;
 if s.estado<>'lobby' then raise exception 'La sala ya fue iniciada'; end if;
 if (select count(*) from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo')<2 then raise exception 'Se necesitan al menos dos jugadores'; end if;
 select * into p from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo' order by random() limit 1;
 v_letter:=substr('ABCDEFGHIJKLMNÑOPQRSTUVWXYZ',1+floor(random()*27)::integer,1);
 v_cat:=case when s.modo_aleatorio then s.categorias[1+floor(random()*array_length(s.categorias,1))::integer] else s.categorias[1] end;
 v_sec:=s.tiempos_snapshot[1];
 update public.papa_caliente_salas set estado='jugando',letra=v_letter,ronda=1,jugador_actual=p.cedula,turno_inicia_en=now(),turno_vence_en=now()+make_interval(secs=>v_sec),tiempo_actual=v_sec where id=p_sala;
 insert into public.papa_caliente_turnos(sala_id,ronda,jugador_cedula,categoria,letra,segundos,inicia_en,vence_en)
 values(p_sala,1,p.cedula,v_cat,v_letter,v_sec,now(),now()+make_interval(secs=>v_sec));
 return jsonb_build_object('iniciada',true,'jugador_actual',p.cedula,'letra',v_letter,'categoria',v_cat,'segundos',v_sec);
end;
$$;

create or replace function public.papa_caliente_responder(p_ced text,p_clave text,p_sala uuid,p_palabra text)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; t public.papa_caliente_turnos%rowtype; v_norm text; v_valid boolean;
begin
 perform public._user(p_ced,p_clave);
 perform pg_advisory_xact_lock(hashtext(p_sala::text),hashtext(p_ced));
 select * into s from public.papa_caliente_salas where id=p_sala for update;
 if not found or s.estado<>'jugando' or s.jugador_actual<>p_ced then raise exception 'No es tu turno'; end if;
 select * into t from public.papa_caliente_turnos where sala_id=p_sala and ronda=s.ronda for update;
 if now()>=t.vence_en then
  update public.papa_caliente_jugadores set estado='eliminado',eliminado_en=now() where sala_id=p_sala and cedula=p_ced;
  update public.papa_caliente_turnos set estado='expirado' where id=t.id;
  if (select count(*) from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo')<=1 then perform public.papa_caliente__finalizar(p_sala); end if;
  return jsonb_build_object('valida',false,'expirado',true,'mensaje','Se agotó el tiempo. Has quedado eliminado.');
 end if;
 if length(btrim(coalesce(p_palabra,'')))<2 or length(p_palabra)>50 then return jsonb_build_object('valida',false,'mensaje','Escribe una palabra de 2 a 50 caracteres.'); end if;
 v_norm:=public.papa_caliente__normaliza(p_palabra);
 if left(v_norm,1)<>public.papa_caliente__normaliza(t.letra) then return jsonb_build_object('valida',false,'mensaje','La palabra debe comenzar con la letra '||t.letra||'.'); end if;
 select exists(select 1 from public.papa_caliente_diccionario where categoria=t.categoria and palabra_normalizada=v_norm) into v_valid;
 if not v_valid then return jsonb_build_object('valida',false,'mensaje','La palabra no aparece en el diccionario de la categoría '||t.categoria||'.'); end if;
 if exists(select 1 from public.papa_caliente_respuestas where sala_id=p_sala and palabra_normalizada=v_norm) then return jsonb_build_object('valida',false,'mensaje','Esa palabra ya fue utilizada en esta partida.'); end if;
 insert into public.papa_caliente_respuestas(sala_id,turno_id,cedula,categoria,letra,palabra,palabra_normalizada)
 values(p_sala,t.id,p_ced,t.categoria,t.letra,btrim(p_palabra),v_norm);
 update public.papa_caliente_turnos set estado='respondido',respondido_en=now(),palabra=btrim(p_palabra),palabra_normalizada=v_norm where id=t.id;
 return jsonb_build_object('valida',true,'mensaje','¡Correcto! Elige a quién pasar la papa.');
end;
$$;

create or replace function public.papa_caliente_pasarpapa(p_ced text,p_clave text,p_sala uuid,p_destino text)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; t public.papa_caliente_turnos%rowtype; v_round integer; v_sec integer; v_letter text; v_cat text;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.papa_caliente_salas where id=p_sala for update;
 if not found or s.estado<>'jugando' or s.jugador_actual<>p_ced then raise exception 'No puedes pasar la papa en este momento'; end if;
 select * into t from public.papa_caliente_turnos where sala_id=p_sala and ronda=s.ronda for update;
 if t.estado<>'respondido' then raise exception 'Primero debes enviar una palabra válida'; end if;
 if now()>=t.vence_en then raise exception 'El tiempo de tu turno terminó'; end if;
 if not exists(select 1 from public.papa_caliente_jugadores where sala_id=p_sala and cedula=p_destino and estado='activo' and cedula<>p_ced) then raise exception 'Selecciona otro jugador activo'; end if;
 v_round:=s.ronda+1;
 v_sec:=coalesce(s.tiempos_snapshot[least(v_round,array_length(s.tiempos_snapshot,1))],5);
 v_letter:=substr('ABCDEFGHIJKLMNÑOPQRSTUVWXYZ',1+floor(random()*27)::integer,1);
 v_cat:=case when s.modo_aleatorio then s.categorias[1+floor(random()*array_length(s.categorias,1))::integer] else s.categorias[1+((v_round-1)%array_length(s.categorias,1))] end;
 update public.papa_caliente_salas set ronda=v_round,jugador_actual=p_destino,letra=v_letter,turno_inicia_en=now(),turno_vence_en=now()+make_interval(secs=>v_sec),tiempo_actual=v_sec where id=p_sala;
 insert into public.papa_caliente_turnos(sala_id,ronda,jugador_cedula,categoria,letra,segundos,inicia_en,vence_en)
 values(p_sala,v_round,p_destino,v_cat,v_letter,v_sec,now(),now()+make_interval(secs=>v_sec));
 return jsonb_build_object('pasada',true,'jugador_actual',p_destino,'letra',v_letter,'categoria',v_cat,'segundos',v_sec);
end;
$$;

create or replace function public.papa_caliente_estado(p_ced text,p_clave text,p_sala uuid)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; t public.papa_caliente_turnos%rowtype;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.papa_caliente_salas where id=p_sala;
 if not found or not exists(select 1 from public.papa_caliente_jugadores where sala_id=p_sala and cedula=p_ced) then raise exception 'No tienes acceso a esta sala'; end if;
 if s.estado='jugando' then
  select * into t from public.papa_caliente_turnos where sala_id=p_sala and ronda=s.ronda;
  if t.estado='activo' and now()>=t.vence_en then
   update public.papa_caliente_jugadores set estado='eliminado',eliminado_en=now() where sala_id=p_sala and cedula=t.jugador_cedula and estado='activo';
   update public.papa_caliente_turnos set estado='expirado' where id=t.id;
   if (select count(*) from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo')<=1 then
    perform public.papa_caliente__finalizar(p_sala);
   else
    update public.papa_caliente_salas set jugador_actual=null,turno_vence_en=null where id=p_sala;
   end if;
   select * into s from public.papa_caliente_salas where id=p_sala;
  end if;
 end if;
 select * into t from public.papa_caliente_turnos where sala_id=p_sala and ronda=s.ronda;
 return jsonb_build_object('sala',jsonb_build_object('id',s.id,'codigo',s.codigo,'estado',s.estado,'anfitrion',s.anfitrion_cedula,'max_jugadores',s.max_jugadores,'ronda',s.ronda,'jugador_actual',s.jugador_actual,'letra',s.letra,'vence_en',s.turno_vence_en,'tiempo_actual',s.tiempo_actual,'categoria',t.categoria,'turno_estado',t.estado),
  'jugadores',(select coalesce(jsonb_agg(jsonb_build_object('cedula',j.cedula,'nombre',j.nombre,'estado',j.estado,'posicion',j.posicion) order by case when j.estado='activo' then 0 else 1 end,j.unido_en),'[]'::jsonb) from public.papa_caliente_jugadores j where j.sala_id=p_sala),
  'resultados',(select coalesce(jsonb_agg(jsonb_build_object('nombre',r.nombre,'posicion',r.posicion,'puntos',r.puntos) order by r.posicion),'[]'::jsonb) from public.papa_caliente_resultados r where r.sala_id=p_sala),
  'mi_turno',(s.jugador_actual=p_ced),'respuesta_aceptada',(t.jugador_cedula=p_ced and t.estado='respondido'));
end;
$$;

revoke all on function public.papa_caliente__normaliza(text), public.papa_caliente__finalizar(uuid) from public,anon,authenticated;
revoke all on function public.papa_caliente_admin_estado(text), public.papa_caliente_admin_guardar(text,integer,integer[],integer[]),
 public.papa_caliente_admin_categoria_guardar(text,text,text[]), public.papa_caliente_crear_sala(text,text,text[],boolean),
 public.papa_caliente_unirse_sala(text,text,text), public.papa_caliente_iniciar(text,text,uuid),
 public.papa_caliente_responder(text,text,uuid,text), public.papa_caliente_pasarpapa(text,text,uuid,text),
 public.papa_caliente_estado(text,text,uuid) from public;
grant execute on function public.papa_caliente_admin_estado(text), public.papa_caliente_admin_guardar(text,integer,integer[],integer[]),
 public.papa_caliente_admin_categoria_guardar(text,text,text[]), public.papa_caliente_crear_sala(text,text,text[],boolean),
 public.papa_caliente_unirse_sala(text,text,text), public.papa_caliente_iniciar(text,text,uuid),
 public.papa_caliente_responder(text,text,uuid,text), public.papa_caliente_pasarpapa(text,text,uuid,text),
 public.papa_caliente_estado(text,text,uuid) to anon,authenticated;
