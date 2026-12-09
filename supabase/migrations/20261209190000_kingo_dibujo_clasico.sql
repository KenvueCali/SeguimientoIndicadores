-- KinGo Dibuja y Adivina · modo clásico.
-- Salas privadas por código. La lectura/escritura se realiza exclusivamente
-- mediante RPC que valida credenciales con public._user. Esta versión no asigna puntos.

create table if not exists public.kingo_dibujo_salas (
  id uuid primary key default gen_random_uuid(),
  codigo text not null unique,
  creador_cedula text not null references public.usuarios(cedula),
  estado text not null default 'lobby' check (estado in ('lobby','jugando','finalizada')),
  max_jugadores integer not null default 12 check (max_jugadores between 3 and 12),
  duracion_segundos integer not null default 90 check (duracion_segundos between 30 and 180),
  jugadores_total integer not null default 0 check (jugadores_total between 0 and 12),
  fase_actual integer not null default 0,
  fase_iniciada_en timestamptz,
  fase_vence_en timestamptz,
  creada_en timestamptz not null default now(),
  iniciada_en timestamptz,
  finalizada_en timestamptz
);
create table if not exists public.kingo_dibujo_jugadores (
  sala_id uuid not null references public.kingo_dibujo_salas(id) on delete cascade,
  cedula text not null references public.usuarios(cedula),
  nombre text not null,
  orden integer not null check (orden between 0 and 11),
  unido_en timestamptz not null default now(),
  primary key (sala_id,cedula),
  unique (sala_id,orden)
);
create table if not exists public.kingo_dibujo_cadenas (
  id uuid primary key default gen_random_uuid(),
  sala_id uuid not null references public.kingo_dibujo_salas(id) on delete cascade,
  autor_cedula text not null,
  orden integer not null check (orden between 0 and 11),
  creada_en timestamptz not null default now(),
  unique (sala_id,autor_cedula),
  unique (sala_id,orden),
  foreign key (sala_id,autor_cedula) references public.kingo_dibujo_jugadores(sala_id,cedula) on delete cascade
);
create table if not exists public.kingo_dibujo_turnos (
  sala_id uuid not null references public.kingo_dibujo_salas(id) on delete cascade,
  fase integer not null check (fase between 0 and 11),
  jugador_cedula text not null,
  cadena_id uuid not null references public.kingo_dibujo_cadenas(id) on delete cascade,
  tipo text not null check (tipo in ('frase','dibujo')),
  payload jsonb not null default '{}'::jsonb,
  completado boolean not null default false,
  omitido boolean not null default false,
  actualizado_en timestamptz not null default now(),
  primary key (sala_id,fase,jugador_cedula),
  unique (sala_id,fase,cadena_id),
  foreign key (sala_id,jugador_cedula) references public.kingo_dibujo_jugadores(sala_id,cedula) on delete cascade
);
create index if not exists kingo_dibujo_jugadores_cedula_idx on public.kingo_dibujo_jugadores(cedula);
create index if not exists kingo_dibujo_salas_creador_idx on public.kingo_dibujo_salas(creador_cedula);
create index if not exists kingo_dibujo_turnos_cadena_fk_idx on public.kingo_dibujo_turnos(cadena_id);
create index if not exists kingo_dibujo_turnos_jugador_fk_idx on public.kingo_dibujo_turnos(sala_id,jugador_cedula);

alter table public.kingo_dibujo_salas enable row level security;
alter table public.kingo_dibujo_jugadores enable row level security;
alter table public.kingo_dibujo_cadenas enable row level security;
alter table public.kingo_dibujo_turnos enable row level security;
revoke all on public.kingo_dibujo_salas,public.kingo_dibujo_jugadores,public.kingo_dibujo_cadenas,public.kingo_dibujo_turnos from anon,authenticated;

do $$
begin
  if not exists(select 1 from pg_policies where schemaname='public' and tablename='kingo_dibujo_salas' and policyname='kingo_dibujo_rpc_only') then
    create policy kingo_dibujo_rpc_only on public.kingo_dibujo_salas for all to anon,authenticated using(false) with check(false);
  end if;
  if not exists(select 1 from pg_policies where schemaname='public' and tablename='kingo_dibujo_jugadores' and policyname='kingo_dibujo_rpc_only') then
    create policy kingo_dibujo_rpc_only on public.kingo_dibujo_jugadores for all to anon,authenticated using(false) with check(false);
  end if;
  if not exists(select 1 from pg_policies where schemaname='public' and tablename='kingo_dibujo_cadenas' and policyname='kingo_dibujo_rpc_only') then
    create policy kingo_dibujo_rpc_only on public.kingo_dibujo_cadenas for all to anon,authenticated using(false) with check(false);
  end if;
  if not exists(select 1 from pg_policies where schemaname='public' and tablename='kingo_dibujo_turnos' and policyname='kingo_dibujo_rpc_only') then
    create policy kingo_dibujo_rpc_only on public.kingo_dibujo_turnos for all to anon,authenticated using(false) with check(false);
  end if;
end $$;

create or replace function public._kingo_dibujo_avanzar(p_sala uuid)
returns void language plpgsql security definer set search_path to public,extensions as $$
declare s public.kingo_dibujo_salas%rowtype; n integer; done_count integer; next_phase integer;
begin
  select * into s from public.kingo_dibujo_salas where id=p_sala for update;
  if s.id is null or s.estado<>'jugando' then return; end if;
  select count(*) into done_count from public.kingo_dibujo_turnos where sala_id=p_sala and fase=s.fase_actual and completado;
  n:=s.jugadores_total;
  if done_count<n and s.fase_vence_en>now() then return; end if;
  if done_count<n then
    update public.kingo_dibujo_turnos set completado=true,omitido=true,payload='{}'::jsonb,actualizado_en=now()
    where sala_id=p_sala and fase=s.fase_actual and not completado;
  end if;
  if s.fase_actual>=n-1 then
    update public.kingo_dibujo_salas set estado='finalizada',finalizada_en=now(),fase_vence_en=null where id=p_sala;
    return;
  end if;
  next_phase:=s.fase_actual+1;
  insert into public.kingo_dibujo_turnos(sala_id,fase,jugador_cedula,cadena_id,tipo)
  select p_sala,next_phase,j.cedula,c.id,case when mod(next_phase,2)=1 then 'dibujo' else 'frase' end
  from public.kingo_dibujo_jugadores j
  join public.kingo_dibujo_cadenas c on c.sala_id=j.sala_id and c.orden=mod(j.orden-next_phase+n,n)
  where j.sala_id=p_sala on conflict(sala_id,fase,jugador_cedula) do nothing;
  update public.kingo_dibujo_salas set fase_actual=next_phase,fase_iniciada_en=now(),
    fase_vence_en=now()+make_interval(secs=>duracion_segundos) where id=p_sala;
end; $$;
revoke all on function public._kingo_dibujo_avanzar(uuid) from public,anon,authenticated;

create or replace function public.kingo_dibujo_crear_sala(p_ced text,p_clave text,p_max_jugadores integer default 12,p_duracion_segundos integer default 90)
returns jsonb language plpgsql security definer set search_path to public,extensions as $$
declare sid uuid; code text; nm text;
begin
  perform public._user(p_ced,p_clave);
  if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en este juego'; end if;
  if p_max_jugadores not between 3 and 12 then raise exception 'El máximo de jugadores debe estar entre 3 y 12'; end if;
  if p_duracion_segundos not between 30 and 180 then raise exception 'El tiempo por turno debe estar entre 30 y 180 segundos'; end if;
  select nombre into nm from public.usuarios where cedula=p_ced;
  loop
    code:=upper(substr(encode(gen_random_bytes(5),'hex'),1,6));
    exit when not exists(select 1 from public.kingo_dibujo_salas where codigo=code);
  end loop;
  insert into public.kingo_dibujo_salas(codigo,creador_cedula,max_jugadores,duracion_segundos)
  values(code,p_ced,p_max_jugadores,p_duracion_segundos) returning id into sid;
  insert into public.kingo_dibujo_jugadores(sala_id,cedula,nombre,orden) values(sid,p_ced,coalesce(nm,p_ced),0);
  return jsonb_build_object('id',sid,'codigo',code);
end; $$;

create or replace function public.kingo_dibujo_unirse_sala(p_ced text,p_clave text,p_codigo text)
returns jsonb language plpgsql security definer set search_path to public,extensions as $$
declare s public.kingo_dibujo_salas%rowtype; nm text; n integer; next_order integer;
begin
  perform public._user(p_ced,p_clave);
  if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en este juego'; end if;
  select * into s from public.kingo_dibujo_salas where codigo=upper(trim(p_codigo)) for update;
  if s.id is null then raise exception 'No encontramos una sala con ese código'; end if;
  if s.estado<>'lobby' then
    if exists(select 1 from public.kingo_dibujo_jugadores where sala_id=s.id and cedula=p_ced) then return jsonb_build_object('id',s.id,'codigo',s.codigo); end if;
    raise exception 'La partida ya comenzó; no admite nuevos jugadores';
  end if;
  if exists(select 1 from public.kingo_dibujo_jugadores where sala_id=s.id and cedula=p_ced) then return jsonb_build_object('id',s.id,'codigo',s.codigo); end if;
  select count(*),coalesce(max(orden),-1)+1 into n,next_order from public.kingo_dibujo_jugadores where sala_id=s.id;
  if n>=s.max_jugadores then raise exception 'La sala ya alcanzó el máximo de jugadores'; end if;
  select nombre into nm from public.usuarios where cedula=p_ced;
  insert into public.kingo_dibujo_jugadores(sala_id,cedula,nombre,orden) values(s.id,p_ced,coalesce(nm,p_ced),next_order);
  return jsonb_build_object('id',s.id,'codigo',s.codigo);
end; $$;

create or replace function public.kingo_dibujo_iniciar(p_ced text,p_clave text,p_sala uuid)
returns jsonb language plpgsql security definer set search_path to public,extensions as $$
declare s public.kingo_dibujo_salas%rowtype; n integer;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.kingo_dibujo_salas where id=p_sala for update;
  if s.id is null then raise exception 'La sala ya no está disponible'; end if;
  if s.creador_cedula<>p_ced then raise exception 'Solo quien creó la sala puede iniciar la partida'; end if;
  if s.estado<>'lobby' then raise exception 'La partida ya comenzó'; end if;
  select count(*) into n from public.kingo_dibujo_jugadores where sala_id=p_sala;
  if n<3 then raise exception 'Se necesitan al menos 3 jugadores para comenzar'; end if;
  insert into public.kingo_dibujo_cadenas(sala_id,autor_cedula,orden)
  select sala_id,cedula,orden from public.kingo_dibujo_jugadores where sala_id=p_sala;
  insert into public.kingo_dibujo_turnos(sala_id,fase,jugador_cedula,cadena_id,tipo)
  select p_sala,0,j.cedula,c.id,'frase' from public.kingo_dibujo_jugadores j
  join public.kingo_dibujo_cadenas c on c.sala_id=j.sala_id and c.autor_cedula=j.cedula where j.sala_id=p_sala;
  update public.kingo_dibujo_salas set estado='jugando',jugadores_total=n,fase_actual=0,
    fase_iniciada_en=now(),fase_vence_en=now()+make_interval(secs=>duracion_segundos),iniciada_en=now() where id=p_sala;
  return public.kingo_dibujo_estado(p_ced,p_clave,p_sala);
end; $$;

create or replace function public.kingo_dibujo_estado(p_ced text,p_clave text,p_sala uuid)
returns jsonb language plpgsql security definer set search_path to public,extensions as $$
declare s public.kingo_dibujo_salas%rowtype; me_turn jsonb; album jsonb; progress jsonb;
begin
  perform public._user(p_ced,p_clave);
  if not exists(select 1 from public.kingo_dibujo_jugadores where sala_id=p_sala and cedula=p_ced) then raise exception 'No perteneces a esta sala'; end if;
  perform public._kingo_dibujo_avanzar(p_sala);
  select * into s from public.kingo_dibujo_salas where id=p_sala;
  select jsonb_build_object('chain_id',t.cadena_id,'kind',t.tipo,'payload',t.payload,'completed',t.completado,'skipped',t.omitido,
    'previous',case when t.fase=0 then null else (
      select jsonb_build_object('kind',prev.tipo,'payload',prev.payload,'skipped',prev.omitido,'author',pj.nombre)
      from public.kingo_dibujo_turnos prev join public.kingo_dibujo_jugadores pj
        on pj.sala_id=prev.sala_id and pj.cedula=prev.jugador_cedula
      where prev.sala_id=t.sala_id and prev.cadena_id=t.cadena_id and prev.fase=t.fase-1
    ) end) into me_turn
  from public.kingo_dibujo_turnos t where t.sala_id=p_sala and t.fase=s.fase_actual and t.jugador_cedula=p_ced;
  select jsonb_build_object(
    'completed',count(*) filter(where t.completado),
    'total',count(*),
    'players',coalesce(jsonb_agg(jsonb_build_object('name',j.nombre,'done',t.completado) order by j.orden),'[]'::jsonb)
  ) into progress
  from public.kingo_dibujo_turnos t join public.kingo_dibujo_jugadores j
    on j.sala_id=t.sala_id and j.cedula=t.jugador_cedula
  where t.sala_id=p_sala and t.fase=s.fase_actual;
  if s.estado='finalizada' then
    select coalesce(jsonb_agg(jsonb_build_object('owner',owner.nombre,
      'steps',(select coalesce(jsonb_agg(jsonb_build_object('kind',t.tipo,'author',author.nombre,'payload',t.payload,'skipped',t.omitido) order by t.fase),'[]'::jsonb)
        from public.kingo_dibujo_turnos t join public.kingo_dibujo_jugadores author
          on author.sala_id=t.sala_id and author.cedula=t.jugador_cedula
        where t.sala_id=c.sala_id and t.cadena_id=c.id)
    ) order by c.orden),'[]'::jsonb) into album
    from public.kingo_dibujo_cadenas c join public.kingo_dibujo_jugadores owner
      on owner.sala_id=c.sala_id and owner.cedula=c.autor_cedula where c.sala_id=p_sala;
  else album:='[]'::jsonb; end if;
  return jsonb_build_object(
    'room',jsonb_build_object('id',s.id,'code',s.codigo,'is_creator',s.creador_cedula=p_ced,'status',s.estado,
      'max_players',s.max_jugadores,'duration',s.duracion_segundos,'phase',s.fase_actual,'total_phases',s.jugadores_total,
      'phase_started_at',s.fase_iniciada_en,'phase_ends_at',s.fase_vence_en,
      'remaining_seconds',case when s.estado='jugando' then greatest(0,ceil(extract(epoch from (s.fase_vence_en-now())))::integer) else 0 end),
    'players',(select coalesce(jsonb_agg(jsonb_build_object('name',j.nombre,'order',j.orden,'joined_at',j.unido_en) order by j.orden),'[]'::jsonb)
      from public.kingo_dibujo_jugadores j where j.sala_id=p_sala),
    'my_turn',me_turn,'progress',coalesce(progress,'{"completed":0,"total":0,"players":[]}'::jsonb),'album',album
  );
end; $$;
revoke all on function public.kingo_dibujo_estado(text,text,uuid) from public,authenticated;
grant execute on function public.kingo_dibujo_estado(text,text,uuid) to anon;

create or replace function public.kingo_dibujo_guardar(p_ced text,p_clave text,p_sala uuid,p_fase integer,p_payload jsonb,p_completar boolean default false)
returns jsonb language plpgsql security definer set search_path to public,extensions as $$
declare t public.kingo_dibujo_turnos%rowtype; payload_safe jsonb:=coalesce(p_payload,'{}'::jsonb); room_status text; current_phase integer;
begin
  perform public._user(p_ced,p_clave);
  select estado,fase_actual into room_status,current_phase from public.kingo_dibujo_salas where id=p_sala;
  if room_status is distinct from 'jugando' then raise exception 'Esta partida no está recibiendo respuestas'; end if;
  if current_phase is distinct from p_fase then raise exception 'El turno cambió. Actualiza la partida antes de enviar'; end if;
  select * into t from public.kingo_dibujo_turnos where sala_id=p_sala and fase=p_fase and jugador_cedula=p_ced for update;
  if t.sala_id is null then raise exception 'No tienes un turno activo'; end if;
  if t.completado then raise exception 'Este turno ya fue enviado'; end if;
  if jsonb_typeof(payload_safe)<>'object' or octet_length(payload_safe::text)>180000 then raise exception 'El contenido supera el tamaño permitido'; end if;
  if t.tipo='frase' then
    if length(coalesce(payload_safe->>'text',''))>220 then raise exception 'La frase no puede superar 220 caracteres'; end if;
    if p_completar and length(btrim(coalesce(payload_safe->>'text','')))<2 then raise exception 'Escribe una frase antes de continuar'; end if;
  else
    if jsonb_typeof(payload_safe->'strokes') is distinct from 'array' then raise exception 'El dibujo no tiene un formato válido'; end if;
    if jsonb_array_length(payload_safe->'strokes')>1200 then raise exception 'El dibujo tiene demasiados trazos'; end if;
    if p_completar and jsonb_array_length(payload_safe->'strokes')=0 then raise exception 'Haz un dibujo antes de continuar'; end if;
  end if;
  update public.kingo_dibujo_turnos set payload=payload_safe,completado=p_completar,omitido=false,actualizado_en=now()
  where sala_id=p_sala and fase=p_fase and jugador_cedula=p_ced;
  perform public._kingo_dibujo_avanzar(p_sala);
  return public.kingo_dibujo_estado(p_ced,p_clave,p_sala);
end; $$;

revoke all on function public.kingo_dibujo_crear_sala(text,text,integer,integer) from public,authenticated;
revoke all on function public.kingo_dibujo_unirse_sala(text,text,text) from public,authenticated;
revoke all on function public.kingo_dibujo_iniciar(text,text,uuid) from public,authenticated;
revoke all on function public.kingo_dibujo_estado(text,text,uuid) from public,authenticated;
revoke all on function public.kingo_dibujo_guardar(text,text,uuid,integer,jsonb,boolean) from public,authenticated;
grant execute on function public.kingo_dibujo_crear_sala(text,text,integer,integer) to anon;
grant execute on function public.kingo_dibujo_unirse_sala(text,text,text) to anon;
grant execute on function public.kingo_dibujo_iniciar(text,text,uuid) to anon;
grant execute on function public.kingo_dibujo_estado(text,text,uuid) to anon;
grant execute on function public.kingo_dibujo_guardar(text,text,uuid,integer,jsonb,boolean) to anon;
