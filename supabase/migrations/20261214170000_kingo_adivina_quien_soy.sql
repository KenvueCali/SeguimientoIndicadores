-- KinGo ¿Adivina quién soy? · opción A
-- Imágenes secretas por jugador, pistas de compañeros y resultados individuales dentro de rondas compartidas.
-- Todas las lecturas/escrituras pasan por RPC con validación de credenciales y vistas filtradas.

create table if not exists public.kingo_adivina_config (
  id boolean primary key default true check (id),
  activo boolean not null default false,
  duracion_segundos integer not null default 300 check (duracion_segundos between 60 and 900),
  rondas_por_partida integer not null default 1 check (rondas_por_partida between 1 and 5),
  pistas_por_jugador integer not null default 3 check (pistas_por_jugador between 1 and 3),
  penalizacion_error integer not null default 0 check (penalizacion_error between 0 and 100),
  recompensa_kingo_por_ronda integer not null default 0 check (recompensa_kingo_por_ronda between 0 and 100000),
  tope_kingo_partida integer check (tope_kingo_partida is null or tope_kingo_partida between 0 and 1000000),
  actualizado_en timestamptz not null default now(),
  actualizado_por text
);
insert into public.kingo_adivina_config(id) values(true) on conflict(id) do nothing;

create table if not exists public.kingo_adivina_imagenes (
  id uuid primary key default gen_random_uuid(),
  titulo text not null check (length(btrim(titulo)) between 2 and 100),
  respuesta text not null check (length(btrim(respuesta)) between 2 and 100),
  alias_respuestas text[] not null default '{}',
  imagen_url text not null check (length(btrim(imagen_url)) between 8 and 480000),
  activa boolean not null default true,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);

create table if not exists public.kingo_adivina_partidas (
  id uuid primary key default gen_random_uuid(),
  codigo text not null unique,
  creador_cedula text not null references public.usuarios(cedula),
  estado text not null default 'lobby' check (estado in ('lobby','jugando','finalizada')),
  max_jugadores integer not null default 4 check (max_jugadores between 2 and 4),
  jugadores_total integer not null default 0 check (jugadores_total between 0 and 4),
  rondas_total integer not null default 1 check (rondas_total between 1 and 5),
  ronda_actual integer not null default 0,
  duracion_segundos integer not null default 300,
  pistas_por_jugador integer not null default 3,
  penalizacion_error integer not null default 0,
  recompensa_kingo_por_ronda integer not null default 0,
  tope_kingo_partida integer,
  creada_en timestamptz not null default now(),
  iniciada_en timestamptz,
  finalizada_en timestamptz
);

create table if not exists public.kingo_adivina_jugadores (
  partida_id uuid not null references public.kingo_adivina_partidas(id) on delete cascade,
  cedula text not null references public.usuarios(cedula),
  nombre text not null,
  orden integer not null check (orden between 0 and 3),
  presente boolean not null default true,
  ultimo_latido timestamptz not null default now(),
  unido_en timestamptz not null default now(),
  primary key(partida_id,cedula),
  unique(partida_id,orden)
);

create table if not exists public.kingo_adivina_rondas (
  id uuid primary key default gen_random_uuid(),
  partida_id uuid not null references public.kingo_adivina_partidas(id) on delete cascade,
  numero integer not null check (numero between 1 and 5),
  estado text not null default 'pistas' check (estado in ('pistas','adivinando','finalizada')),
  iniciada_en timestamptz,
  vence_en timestamptz,
  finalizada_en timestamptz,
  unique(partida_id,numero),
  unique(id,partida_id)
);

create table if not exists public.kingo_adivina_asignaciones (
  ronda_id uuid not null references public.kingo_adivina_rondas(id) on delete cascade,
  partida_id uuid not null,
  propietario_cedula text not null,
  imagen_id uuid not null references public.kingo_adivina_imagenes(id),
  titulo_snapshot text not null,
  respuesta_snapshot text not null,
  alias_snapshot text[] not null default '{}',
  imagen_url_snapshot text not null,
  primary key(ronda_id,propietario_cedula),
  unique(ronda_id,imagen_id),
  foreign key(ronda_id,partida_id) references public.kingo_adivina_rondas(id,partida_id) on delete cascade,
  foreign key(partida_id,propietario_cedula) references public.kingo_adivina_jugadores(partida_id,cedula) on delete cascade
);

create table if not exists public.kingo_adivina_pistas (
  id uuid primary key default gen_random_uuid(),
  ronda_id uuid not null references public.kingo_adivina_rondas(id) on delete cascade,
  partida_id uuid not null,
  propietario_cedula text not null,
  autor_cedula text not null,
  numero smallint not null check (numero between 1 and 3),
  texto text not null check (length(btrim(texto)) between 2 and 180),
  creada_en timestamptz not null default now(),
  unique(ronda_id,propietario_cedula,autor_cedula,numero),
  foreign key(ronda_id,partida_id) references public.kingo_adivina_rondas(id,partida_id) on delete cascade,
  foreign key(partida_id,propietario_cedula) references public.kingo_adivina_jugadores(partida_id,cedula) on delete cascade,
  foreign key(partida_id,autor_cedula) references public.kingo_adivina_jugadores(partida_id,cedula) on delete cascade,
  check(propietario_cedula<>autor_cedula)
);

create table if not exists public.kingo_adivina_pistas_solicitadas (
  ronda_id uuid not null references public.kingo_adivina_rondas(id) on delete cascade,
  propietario_cedula text not null,
  pista_id uuid not null references public.kingo_adivina_pistas(id) on delete cascade,
  solicitada_en timestamptz not null default now(),
  primary key(ronda_id,propietario_cedula,pista_id)
);

create table if not exists public.kingo_adivina_intentos (
  id uuid primary key default gen_random_uuid(),
  ronda_id uuid not null references public.kingo_adivina_rondas(id) on delete cascade,
  cedula text not null references public.usuarios(cedula),
  respuesta text not null,
  correcta boolean not null,
  penalizacion integer not null default 0,
  creada_en timestamptz not null default now()
);

create table if not exists public.kingo_adivina_resultados (
  ronda_id uuid not null references public.kingo_adivina_rondas(id) on delete cascade,
  partida_id uuid not null,
  cedula text not null references public.usuarios(cedula),
  adivino boolean not null default false,
  puntos_internos integer not null default 0,
  puntos_kingo integer not null default 0,
  intentos integer not null default 0,
  pistas_solicitadas integer not null default 0,
  resuelto_en timestamptz,
  primary key(ronda_id,cedula),
  foreign key(partida_id,cedula) references public.kingo_adivina_jugadores(partida_id,cedula) on delete cascade,
  foreign key(ronda_id,partida_id) references public.kingo_adivina_rondas(id,partida_id) on delete cascade
);

create index if not exists kingo_adivina_jugadores_latido_idx on public.kingo_adivina_jugadores(partida_id,presente,ultimo_latido);
create index if not exists kingo_adivina_pistas_owner_idx on public.kingo_adivina_pistas(ronda_id,propietario_cedula,creada_en);
create index if not exists kingo_adivina_resultados_partida_idx on public.kingo_adivina_resultados(partida_id,cedula);

alter table public.kingo_adivina_config enable row level security;
alter table public.kingo_adivina_imagenes enable row level security;
alter table public.kingo_adivina_partidas enable row level security;
alter table public.kingo_adivina_jugadores enable row level security;
alter table public.kingo_adivina_rondas enable row level security;
alter table public.kingo_adivina_asignaciones enable row level security;
alter table public.kingo_adivina_pistas enable row level security;
alter table public.kingo_adivina_pistas_solicitadas enable row level security;
alter table public.kingo_adivina_intentos enable row level security;
alter table public.kingo_adivina_resultados enable row level security;
revoke all on public.kingo_adivina_config,public.kingo_adivina_imagenes,public.kingo_adivina_partidas,public.kingo_adivina_jugadores,public.kingo_adivina_rondas,public.kingo_adivina_asignaciones,public.kingo_adivina_pistas,public.kingo_adivina_pistas_solicitadas,public.kingo_adivina_intentos,public.kingo_adivina_resultados from anon,authenticated;

create or replace function public._kingo_adivina_nueva_ronda(p_partida uuid,p_numero integer)
returns uuid language plpgsql security definer set search_path to public,extensions as $$
declare v_round uuid; v_count integer; v_images integer;
begin
  select count(*) into v_count from public.kingo_adivina_jugadores where partida_id=p_partida and presente;
  select count(*) into v_images from public.kingo_adivina_imagenes where activa;
  if v_count<2 or v_count>4 then raise exception 'La partida necesita entre 2 y 4 participantes presentes'; end if;
  if v_images<v_count then raise exception 'El catálogo necesita al menos una imagen activa por participante'; end if;
  insert into public.kingo_adivina_rondas(partida_id,numero) values(p_partida,p_numero) returning id into v_round;
  with players as (
    select cedula,row_number() over(order by orden) rn from public.kingo_adivina_jugadores where partida_id=p_partida and presente
  )
  insert into public.kingo_adivina_asignaciones(ronda_id,partida_id,propietario_cedula,imagen_id,titulo_snapshot,respuesta_snapshot,alias_snapshot,imagen_url_snapshot)
  select v_round,p_partida,p.cedula,i.id,i.titulo,i.respuesta,i.alias_respuestas,i.imagen_url
  from players p join (select id,titulo,respuesta,alias_respuestas,imagen_url,row_number() over(order by random()) rn
    from public.kingo_adivina_imagenes where activa) i on i.rn=p.rn;
  insert into public.kingo_adivina_resultados(ronda_id,partida_id,cedula)
  select v_round,p_partida,cedula from public.kingo_adivina_jugadores where partida_id=p_partida and presente;
  update public.kingo_adivina_partidas set ronda_actual=p_numero where id=p_partida;
  return v_round;
end $$;

create or replace function public._kingo_adivina_avanzar(p_partida uuid)
returns void language plpgsql security definer set search_path to public,extensions as $$
declare s public.kingo_adivina_partidas%rowtype; r public.kingo_adivina_rondas%rowtype; v_pendientes integer;
begin
  select * into s from public.kingo_adivina_partidas where id=p_partida for update;
  if s.estado<>'jugando' then return; end if;
  select * into r from public.kingo_adivina_rondas where partida_id=p_partida and numero=s.ronda_actual for update;
  if r.id is null then return; end if;
  if r.estado='adivinando' and r.vence_en<=now() then
    update public.kingo_adivina_resultados set resuelto_en=now(),adivino=false
    where ronda_id=r.id and resuelto_en is null;
    update public.kingo_adivina_rondas set estado='finalizada',finalizada_en=now() where id=r.id;
  elsif r.estado='adivinando' then
    select count(*) into v_pendientes from public.kingo_adivina_resultados where ronda_id=r.id and resuelto_en is null;
    if v_pendientes=0 then update public.kingo_adivina_rondas set estado='finalizada',finalizada_en=now() where id=r.id; end if;
  end if;
  select * into r from public.kingo_adivina_rondas where id=r.id;
  if r.estado='finalizada' then
    if s.ronda_actual<s.rondas_total then
      perform public._kingo_adivina_nueva_ronda(p_partida,s.ronda_actual+1);
    else
      update public.kingo_adivina_partidas set estado='finalizada',finalizada_en=now() where id=p_partida;
    end if;
  end if;
end $$;

create or replace function public.kingo_adivina_disponibilidad()
returns jsonb language sql stable security definer set search_path to public as $$
  select jsonb_build_object('activo',coalesce((select activo from public.kingo_adivina_config where id=true),false));
$$;

create or replace function public.kingo_adivina_admin_estado(p_admin text)
returns jsonb language plpgsql security definer set search_path to public,extensions as $$
declare c public.kingo_adivina_config%rowtype; imgs jsonb;
begin
  perform public._admin(p_admin);
  select * into c from public.kingo_adivina_config where id=true;
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'titulo',titulo,'respuesta',respuesta,'alias_respuestas',alias_respuestas,'imagen_url',imagen_url,'activa',activa) order by titulo),'[]'::jsonb)
    into imgs from public.kingo_adivina_imagenes;
  return jsonb_build_object('config',to_jsonb(c),'imagenes',imgs);
end $$;

create or replace function public.kingo_adivina_admin_config_guardar(
  p_admin text,p_activo boolean,p_duracion_segundos integer,p_rondas integer,p_pistas integer,
  p_penalizacion integer,p_recompensa_kingo integer,p_tope_kingo integer default null
) returns jsonb language plpgsql security definer set search_path to public,extensions as $$
begin
  perform public._admin(p_admin);
  if coalesce(p_activo,false) and (select count(*) from public.kingo_adivina_imagenes where activa)<2 then
    raise exception 'Agrega al menos dos imágenes activas antes de publicar el juego';
  end if;
  if p_duracion_segundos not between 60 and 900 or p_rondas not between 1 and 5 or p_pistas not between 1 and 3
    or p_penalizacion not between 0 and 100 or p_recompensa_kingo not between 0 and 100000
    or (p_tope_kingo is not null and p_tope_kingo not between 0 and 1000000) then
    raise exception 'Revisa los valores de configuración';
  end if;
  update public.kingo_adivina_config set activo=coalesce(p_activo,false),duracion_segundos=p_duracion_segundos,
    rondas_por_partida=p_rondas,pistas_por_jugador=p_pistas,penalizacion_error=p_penalizacion,
    recompensa_kingo_por_ronda=p_recompensa_kingo,tope_kingo_partida=p_tope_kingo,
    actualizado_en=now(),actualizado_por='Administrador' where id=true;
  return public.kingo_adivina_admin_estado(p_admin);
end $$;

create or replace function public.kingo_adivina_admin_imagen_guardar(
  p_admin text,p_id uuid,p_titulo text,p_respuesta text,p_alias text[],p_imagen_url text,p_activa boolean
) returns jsonb language plpgsql security definer set search_path to public,extensions as $$
declare v_id uuid;
begin
  perform public._admin(p_admin);
  if length(btrim(coalesce(p_titulo,''))) not between 2 and 100 or length(btrim(coalesce(p_respuesta,''))) not between 2 and 100
    or length(btrim(coalesce(p_imagen_url,'')))<8 or length(p_imagen_url)>480000 then raise exception 'Completa título, respuesta e imagen válida'; end if;
  if p_id is null then
    insert into public.kingo_adivina_imagenes(titulo,respuesta,alias_respuestas,imagen_url,activa)
    values(btrim(p_titulo),btrim(p_respuesta),coalesce(p_alias,'{}'),btrim(p_imagen_url),coalesce(p_activa,true)) returning id into v_id;
  else
    update public.kingo_adivina_imagenes set titulo=btrim(p_titulo),respuesta=btrim(p_respuesta),alias_respuestas=coalesce(p_alias,'{}'),
      imagen_url=btrim(p_imagen_url),activa=coalesce(p_activa,false),actualizado_en=now() where id=p_id returning id into v_id;
    if v_id is null then raise exception 'La imagen ya no existe'; end if;
  end if;
  return jsonb_build_object('id',v_id);
end $$;

create or replace function public.kingo_adivina_admin_imagen_eliminar(p_admin text,p_id uuid)
returns jsonb language plpgsql security definer set search_path to public,extensions as $$
begin
  perform public._admin(p_admin);
  if exists(select 1 from public.kingo_adivina_asignaciones where imagen_id=p_id) then
    update public.kingo_adivina_imagenes set activa=false,actualizado_en=now() where id=p_id;
  else delete from public.kingo_adivina_imagenes where id=p_id; end if;
  return jsonb_build_object('ok',true);
end $$;

create or replace function public.kingo_adivina_crear_sala(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path to public,extensions as $$
declare sid uuid; code text; nm text; c public.kingo_adivina_config%rowtype;
begin
  perform public._user(p_ced,p_clave);
  select * into c from public.kingo_adivina_config where id=true;
  if not c.activo then raise exception 'El juego no está disponible en este momento'; end if;
  if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa'; end if;
  select nombre into nm from public.usuarios where cedula=p_ced;
  loop code:=upper(substr(encode(gen_random_bytes(5),'hex'),1,6)); exit when not exists(select 1 from public.kingo_adivina_partidas where codigo=code); end loop;
  insert into public.kingo_adivina_partidas(codigo,creador_cedula,rondas_total,duracion_segundos,pistas_por_jugador,penalizacion_error,recompensa_kingo_por_ronda,tope_kingo_partida)
  values(code,p_ced,c.rondas_por_partida,c.duracion_segundos,c.pistas_por_jugador,c.penalizacion_error,c.recompensa_kingo_por_ronda,c.tope_kingo_partida) returning id into sid;
  insert into public.kingo_adivina_jugadores(partida_id,cedula,nombre,orden) values(sid,p_ced,coalesce(nm,p_ced),0);
  return jsonb_build_object('id',sid,'codigo',code);
end $$;

create or replace function public.kingo_adivina_unirse_sala(p_ced text,p_clave text,p_codigo text)
returns jsonb language plpgsql security definer set search_path to public,extensions as $$
declare s public.kingo_adivina_partidas%rowtype; nm text; n integer; ord integer;
begin
  perform public._user(p_ced,p_clave);
  if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa'; end if;
  select * into s from public.kingo_adivina_partidas where codigo=upper(trim(p_codigo)) for update;
  if s.id is null then raise exception 'No encontramos una sala con ese código'; end if;
  if s.estado<>'lobby' then
    if exists(select 1 from public.kingo_adivina_jugadores where partida_id=s.id and cedula=p_ced) then return jsonb_build_object('id',s.id,'codigo',s.codigo); end if;
    raise exception 'La partida ya comenzó';
  end if;
  if exists(select 1 from public.kingo_adivina_jugadores where partida_id=s.id and cedula=p_ced) then
    update public.kingo_adivina_jugadores set presente=true,ultimo_latido=now() where partida_id=s.id and cedula=p_ced;
    return jsonb_build_object('id',s.id,'codigo',s.codigo);
  end if;
  select count(*),coalesce(max(orden),-1)+1 into n,ord from public.kingo_adivina_jugadores where partida_id=s.id and presente;
  if n>=s.max_jugadores then raise exception 'La sala ya está completa'; end if;
  select nombre into nm from public.usuarios where cedula=p_ced;
  insert into public.kingo_adivina_jugadores(partida_id,cedula,nombre,orden) values(s.id,p_ced,coalesce(nm,p_ced),ord);
  return jsonb_build_object('id',s.id,'codigo',s.codigo);
end $$;

create or replace function public.kingo_adivina_iniciar(p_ced text,p_clave text,p_partida uuid)
returns jsonb language plpgsql security definer set search_path to public,extensions as $$
declare s public.kingo_adivina_partidas%rowtype; n integer; stale integer;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.kingo_adivina_partidas where id=p_partida for update;
  if s.id is null or s.creador_cedula<>p_ced then raise exception 'Solo el anfitrión puede iniciar'; end if;
  if s.estado<>'lobby' then raise exception 'La partida ya comenzó'; end if;
  update public.kingo_adivina_jugadores set presente=false where partida_id=p_partida and ultimo_latido<now()-interval '60 seconds';
  select count(*) into n from public.kingo_adivina_jugadores where partida_id=p_partida and presente;
  if n<2 or n>4 then raise exception 'Se necesitan entre 2 y 4 jugadores presentes para iniciar'; end if;
  update public.kingo_adivina_partidas set estado='jugando',jugadores_total=n,iniciada_en=now() where id=p_partida;
  perform public._kingo_adivina_nueva_ronda(p_partida,1);
  return public.kingo_adivina_estado(p_ced,p_clave,p_partida);
end $$;

create or replace function public.kingo_adivina_estado(p_ced text,p_clave text,p_partida uuid)
returns jsonb language plpgsql security definer set search_path to public,extensions as $$
declare s public.kingo_adivina_partidas%rowtype; r public.kingo_adivina_rondas%rowtype; myres jsonb; imgs jsonb; players jsonb; mine jsonb; summary jsonb;
begin
  perform public._user(p_ced,p_clave);
  update public.kingo_adivina_jugadores set ultimo_latido=now() where partida_id=p_partida and cedula=p_ced and presente;
  if not exists(select 1 from public.kingo_adivina_jugadores where partida_id=p_partida and cedula=p_ced and presente) then raise exception 'No perteneces a esta partida'; end if;
  perform public._kingo_adivina_avanzar(p_partida);
  select * into s from public.kingo_adivina_partidas where id=p_partida;
  select * into r from public.kingo_adivina_rondas where partida_id=p_partida and numero=s.ronda_actual;
  select coalesce(jsonb_agg(jsonb_build_object('cedula',j.cedula,'nombre',j.nombre,'orden',j.orden,
    'adivino',coalesce(res.adivino,false),'resuelto',res.resuelto_en is not null,
    'puntos_internos',coalesce(res.puntos_internos,0),'puntos_kingo',coalesce(res.puntos_kingo,0))
    order by j.orden),'[]'::jsonb) into players
  from public.kingo_adivina_jugadores j left join public.kingo_adivina_resultados res on res.partida_id=j.partida_id and res.cedula=j.cedula and res.ronda_id=r.id
  where j.partida_id=p_partida and j.presente;
  select coalesce(jsonb_agg(jsonb_build_object('propietario',j.nombre,'propietario_cedula',j.cedula,
    'imagen_url',a.imagen_url_snapshot,
    'mis_pistas',coalesce((select jsonb_agg(jsonb_build_object('numero',h.numero,'texto',h.texto) order by h.numero)
      from public.kingo_adivina_pistas h where h.ronda_id=r.id and h.propietario_cedula=j.cedula and h.autor_cedula=p_ced),'[]'::jsonb))
    order by j.orden),'[]'::jsonb) into imgs
  from public.kingo_adivina_asignaciones a
  join public.kingo_adivina_jugadores j on j.partida_id=a.partida_id and j.cedula=a.propietario_cedula
  where a.ronda_id=r.id and a.propietario_cedula<>p_ced and j.presente;
  select coalesce(jsonb_agg(jsonb_build_object('numero',n,'texto',texto) order by n),'[]'::jsonb) into mine
    from (select row_number() over(order by q.solicitada_en) n,h.texto
      from public.kingo_adivina_pistas_solicitadas q join public.kingo_adivina_pistas h on h.id=q.pista_id
      where q.ronda_id=r.id and q.propietario_cedula=p_ced) requested;
  select jsonb_build_object('puntos_internos',coalesce(sum(puntos_internos),0),'rondas_ganadas',count(*) filter(where adivino),
    'puntos_kingo',coalesce(sum(puntos_kingo),0))
    into summary from public.kingo_adivina_resultados where partida_id=p_partida and cedula=p_ced;
  select to_jsonb(x) into myres from public.kingo_adivina_resultados x where x.ronda_id=r.id and x.cedula=p_ced;
  return jsonb_build_object('room',jsonb_build_object('id',s.id,'code',s.codigo,'is_creator',s.creador_cedula=p_ced,
    'status',s.estado,'round',s.ronda_actual,'rounds_total',s.rondas_total,'round_status',r.estado,
    'ends_at',r.vence_en,'duration',s.duracion_segundos,'hints_limit',s.pistas_por_jugador,
    'wrong_penalty',s.penalizacion_error,'reward_per_round',s.recompensa_kingo_por_ronda),
    'players',players,'visible_images',coalesce(imgs,'[]'::jsonb),'my_result',myres,
    'my_requested_hints',coalesce(mine,'[]'::jsonb),'summary',summary);
end $$;

create or replace function public.kingo_adivina_guardar_pista(p_ced text,p_clave text,p_partida uuid,p_propietario text,p_numero integer,p_texto text)
returns jsonb language plpgsql security definer set search_path to public,extensions as $$
declare r public.kingo_adivina_rondas%rowtype; maxh integer;
begin
  perform public._user(p_ced,p_clave);
  select * into r from public.kingo_adivina_rondas where partida_id=p_partida and numero=(select ronda_actual from public.kingo_adivina_partidas where id=p_partida);
  if r.estado<>'pistas' then raise exception 'La preparación de pistas ya terminó'; end if;
  if p_ced=p_propietario then raise exception 'No puedes preparar pistas para tu propia imagen'; end if;
  if not exists(select 1 from public.kingo_adivina_jugadores where partida_id=p_partida and cedula=p_ced and presente)
    or not exists(select 1 from public.kingo_adivina_jugadores where partida_id=p_partida and cedula=p_propietario and presente) then
    raise exception 'Solo los participantes presentes pueden preparar pistas';
  end if;
  if p_numero not between 1 and 3 or length(btrim(coalesce(p_texto,''))) not between 2 and 180 then raise exception 'La pista debe tener entre 2 y 180 caracteres'; end if;
  if not exists(select 1 from public.kingo_adivina_asignaciones where ronda_id=r.id and propietario_cedula=p_propietario) then raise exception 'Ese jugador no pertenece a esta ronda'; end if;
  select pistas_por_jugador into maxh from public.kingo_adivina_partidas where id=p_partida;
  if p_numero>maxh then raise exception 'Superaste el máximo de pistas permitido'; end if;
  insert into public.kingo_adivina_pistas(ronda_id,partida_id,propietario_cedula,autor_cedula,numero,texto)
  values(r.id,p_partida,p_propietario,p_ced,p_numero,btrim(p_texto))
  on conflict(ronda_id,propietario_cedula,autor_cedula,numero) do update set texto=excluded.texto,creada_en=now();
  return jsonb_build_object('ok',true);
end $$;

create or replace function public.kingo_adivina_iniciar_adivinanzas(p_ced text,p_clave text,p_partida uuid)
returns jsonb language plpgsql security definer set search_path to public,extensions as $$
declare s public.kingo_adivina_partidas%rowtype; r public.kingo_adivina_rondas%rowtype;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.kingo_adivina_partidas where id=p_partida for update;
  if s.creador_cedula<>p_ced then raise exception 'Solo el anfitrión puede iniciar las adivinanzas'; end if;
  select * into r from public.kingo_adivina_rondas where partida_id=p_partida and numero=s.ronda_actual for update;
  if r.estado<>'pistas' then raise exception 'La ronda ya está en curso'; end if;
  if exists(select 1 from public.kingo_adivina_asignaciones a where a.ronda_id=r.id
    and not exists(select 1 from public.kingo_adivina_pistas h where h.ronda_id=r.id and h.propietario_cedula=a.propietario_cedula)) then
    raise exception 'Todavía faltan pistas para uno o más participantes';
  end if;
  update public.kingo_adivina_rondas set estado='adivinando',iniciada_en=now(),vence_en=now()+make_interval(secs=>s.duracion_segundos) where id=r.id;
  return public.kingo_adivina_estado(p_ced,p_clave,p_partida);
end $$;

create or replace function public.kingo_adivina_solicitar_pista(p_ced text,p_clave text,p_partida uuid)
returns jsonb language plpgsql security definer set search_path to public,extensions as $$
declare r public.kingo_adivina_rondas%rowtype; h record; requested integer; maxh integer;
begin
  perform public._user(p_ced,p_clave);
  select * into r from public.kingo_adivina_rondas where partida_id=p_partida and numero=(select ronda_actual from public.kingo_adivina_partidas where id=p_partida);
  if r.estado<>'adivinando' or r.vence_en<=now() then raise exception 'La ronda no está recibiendo solicitudes de pistas'; end if;
  if not exists(select 1 from public.kingo_adivina_resultados where ronda_id=r.id and cedula=p_ced and resuelto_en is null) then raise exception 'No tienes un enfrentamiento activo en esta ronda'; end if;
  select pistas_por_jugador into maxh from public.kingo_adivina_partidas where id=p_partida;
  select count(*) into requested from public.kingo_adivina_pistas_solicitadas where ronda_id=r.id and propietario_cedula=p_ced;
  if requested>=maxh then raise exception 'Ya solicitaste todas las pistas disponibles'; end if;
  select p.* into h from public.kingo_adivina_pistas p
  where p.ronda_id=r.id and p.propietario_cedula=p_ced
    and not exists(select 1 from public.kingo_adivina_pistas_solicitadas q where q.ronda_id=r.id and q.propietario_cedula=p_ced and q.pista_id=p.id)
  order by p.numero,p.creada_en limit 1;
  if h.id is null then raise exception 'Tus compañeros todavía no han preparado más pistas'; end if;
  insert into public.kingo_adivina_pistas_solicitadas(ronda_id,propietario_cedula,pista_id) values(r.id,p_ced,h.id);
  update public.kingo_adivina_resultados set pistas_solicitadas=pistas_solicitadas+1 where ronda_id=r.id and cedula=p_ced;
  return jsonb_build_object('numero',requested+1,'texto',h.texto);
end $$;

create or replace function public.kingo_adivina_adivinar(p_ced text,p_clave text,p_partida uuid,p_respuesta text)
returns jsonb language plpgsql security definer set search_path to public,extensions as $$
declare r public.kingo_adivina_rondas%rowtype; a public.kingo_adivina_asignaciones%rowtype; im public.kingo_adivina_imagenes%rowtype;
  s public.kingo_adivina_partidas%rowtype; res public.kingo_adivina_resultados%rowtype; ok boolean:=false; penalty integer:=0; reward integer:=0; prior_reward integer:=0; mes text;
  normalized text; expected text; aliases text[];
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.kingo_adivina_partidas where id=p_partida for update;
  select * into r from public.kingo_adivina_rondas where partida_id=p_partida and numero=s.ronda_actual for update;
  if r.estado<>'adivinando' or r.vence_en<=now() then raise exception 'El tiempo para adivinar terminó'; end if;
  select * into res from public.kingo_adivina_resultados where ronda_id=r.id and cedula=p_ced for update;
  if res.ronda_id is null or res.resuelto_en is not null then raise exception 'Tu enfrentamiento ya terminó'; end if;
  select * into a from public.kingo_adivina_asignaciones where ronda_id=r.id and propietario_cedula=p_ced;
  normalized:=lower(regexp_replace(btrim(coalesce(p_respuesta,'')),'[^[:alnum:]]','','g'));
  expected:=lower(regexp_replace(btrim(a.respuesta_snapshot),'[^[:alnum:]]','','g'));
  ok:=normalized=expected or exists(select 1 from unnest(a.alias_snapshot) x where normalized=lower(regexp_replace(btrim(x),'[^[:alnum:]]','','g')));
  if not ok then
    penalty:=s.penalizacion_error;
    insert into public.kingo_adivina_intentos(ronda_id,cedula,respuesta,correcta,penalizacion)
    values(r.id,p_ced,left(btrim(coalesce(p_respuesta,'')),180),false,penalty);
    update public.kingo_adivina_resultados set intentos=intentos+1,puntos_internos=puntos_internos-penalty where ronda_id=r.id and cedula=p_ced;
    return jsonb_build_object('correcta',false,'penalizacion',penalty,'mensaje','No es correcto. Puedes volver a intentarlo.');
  end if;
  select coalesce(sum(puntos_kingo),0) into prior_reward from public.kingo_adivina_resultados where partida_id=p_partida and cedula=p_ced;
  reward:=s.recompensa_kingo_por_ronda;
  if s.tope_kingo_partida is not null then reward:=greatest(0,least(reward,s.tope_kingo_partida-prior_reward)); end if;
  insert into public.kingo_adivina_intentos(ronda_id,cedula,respuesta,correcta,penalizacion)
  values(r.id,p_ced,left(btrim(coalesce(p_respuesta,'')),180),true,0);
  update public.kingo_adivina_resultados set adivino=true,resuelto_en=now(),intentos=intentos+1,
    puntos_internos=puntos_internos+100,puntos_kingo=reward where ronda_id=r.id and cedula=p_ced;
  if reward>0 then
    mes:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
    insert into public.ajustes_puntos_admin(cedula,categoria,puntos,motivo,mes,creado_por)
    values(p_ced,'sala_juegos',reward,'KinGo ¿Adivina quién soy? · ronda '||s.numero||' · partida '||p_partida::text,mes,'KinGo ¿Adivina quién soy?');
  end if;
  perform public._kingo_adivina_avanzar(p_partida);
  return jsonb_build_object('correcta',true,'puntos_internos',100,'puntos_kingo',reward,'mensaje','¡Correcto! Ganaste tu enfrentamiento. La ronda continúa para los demás.');
end $$;

revoke all on function public._kingo_adivina_nueva_ronda(uuid,integer) from public,anon,authenticated;
revoke all on function public._kingo_adivina_avanzar(uuid) from public,anon,authenticated;
revoke all on function public.kingo_adivina_disponibilidad() from public,authenticated;
grant execute on function public.kingo_adivina_disponibilidad() to anon;
revoke all on function public.kingo_adivina_admin_estado(text) from public,anon,authenticated;
revoke all on function public.kingo_adivina_admin_config_guardar(text,boolean,integer,integer,integer,integer,integer,integer) from public,anon,authenticated;
revoke all on function public.kingo_adivina_admin_imagen_guardar(text,uuid,text,text,text[],text,boolean) from public,anon,authenticated;
revoke all on function public.kingo_adivina_admin_imagen_eliminar(text,uuid) from public,anon,authenticated;

create or replace function public.kingo_adivina_salir(p_ced text,p_clave text,p_partida uuid)
returns jsonb language plpgsql security definer set search_path to public,extensions as $$
declare s public.kingo_adivina_partidas%rowtype; next_host text; r_id uuid;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.kingo_adivina_partidas where id=p_partida for update;
  if s.id is null then return jsonb_build_object('ok',true); end if;
  update public.kingo_adivina_jugadores set presente=false where partida_id=p_partida and cedula=p_ced;
  if s.estado='jugando' then
    select id into r_id from public.kingo_adivina_rondas where partida_id=p_partida and numero=s.ronda_actual;
    update public.kingo_adivina_resultados set adivino=false,resuelto_en=now()
      where ronda_id=r_id and cedula=p_ced and resuelto_en is null;
    delete from public.kingo_adivina_pistas where ronda_id=r_id and propietario_cedula=p_ced;
    delete from public.kingo_adivina_asignaciones where ronda_id=r_id and propietario_cedula=p_ced;
    perform public._kingo_adivina_avanzar(p_partida);
  elsif s.estado='lobby' and s.creador_cedula=p_ced then
    select cedula into next_host from public.kingo_adivina_jugadores
      where partida_id=p_partida and presente order by orden limit 1;
    if next_host is null then
      update public.kingo_adivina_partidas set estado='finalizada',finalizada_en=now() where id=p_partida;
    else
      update public.kingo_adivina_partidas set creador_cedula=next_host where id=p_partida;
    end if;
  end if;
  return jsonb_build_object('ok',true);
end $$;

revoke all on function public.kingo_adivina_salir(text,text,uuid) from public,authenticated;
revoke all on function public.kingo_adivina_crear_sala(text,text) from public,authenticated;
revoke all on function public.kingo_adivina_unirse_sala(text,text,text) from public,authenticated;
revoke all on function public.kingo_adivina_iniciar(text,text,uuid) from public,authenticated;
revoke all on function public.kingo_adivina_estado(text,text,uuid) from public,authenticated;
revoke all on function public.kingo_adivina_guardar_pista(text,text,uuid,text,integer,text) from public,authenticated;
revoke all on function public.kingo_adivina_iniciar_adivinanzas(text,text,uuid) from public,authenticated;
revoke all on function public.kingo_adivina_solicitar_pista(text,text,uuid) from public,authenticated;
revoke all on function public.kingo_adivina_adivinar(text,text,uuid,text) from public,authenticated;
grant execute on function public.kingo_adivina_admin_estado(text) to anon;
grant execute on function public.kingo_adivina_admin_config_guardar(text,boolean,integer,integer,integer,integer,integer,integer) to anon;
grant execute on function public.kingo_adivina_admin_imagen_guardar(text,uuid,text,text,text[],text,boolean) to anon;
grant execute on function public.kingo_adivina_admin_imagen_eliminar(text,uuid) to anon;
grant execute on function public.kingo_adivina_salir(text,text,uuid) to anon;
grant execute on function public.kingo_adivina_crear_sala(text,text) to anon;
grant execute on function public.kingo_adivina_unirse_sala(text,text,text) to anon;
grant execute on function public.kingo_adivina_iniciar(text,text,uuid) to anon;
grant execute on function public.kingo_adivina_estado(text,text,uuid) to anon;
grant execute on function public.kingo_adivina_guardar_pista(text,text,uuid,text,integer,text) to anon;
grant execute on function public.kingo_adivina_iniciar_adivinanzas(text,text,uuid) to anon;
grant execute on function public.kingo_adivina_solicitar_pista(text,text,uuid) to anon;
grant execute on function public.kingo_adivina_adivinar(text,text,uuid,text) to anon;
