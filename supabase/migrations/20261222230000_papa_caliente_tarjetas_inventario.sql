-- Papa Caliente: catálogo, inventario privado y reparto inicial/por ronda.
-- Migración aplicada en producción el 2026-12-22. Las tarjetas permanecen desactivadas por defecto.

begin;

alter table public.papa_caliente_salas
  add column if not exists tarjetas_habilitadas boolean not null default false,
  add column if not exists tarjetas_config jsonb not null default '{}'::jsonb;

create table if not exists public.papa_caliente_tarjetas_catalogo (
  clave text primary key,
  nombre text not null,
  categoria text not null check (categoria in ('defensiva','estrategica','ofensiva')),
  descripcion text not null,
  peso integer not null check (peso >= 0),
  activa boolean not null default true,
  creada_en timestamptz not null default clock_timestamp()
);

insert into public.papa_caliente_tarjetas_catalogo
  (clave,nombre,categoria,descripcion,peso,activa)
values
  ('tiempo_extra','Tiempo extra','defensiva','Añade hasta 60 segundos al reloj global de la ronda, respetando el límite acumulado.',8,true),
  ('pasar_turno','Pasar turno','estrategica','Permite elegir a otro jugador activo para recibir la papa sin reiniciar el reloj global.',7,true),
  ('reverso','Reverso','estrategica','Invierte el sentido de la secuencia de circulación.',4,true),
  ('eliminacion','Eliminación','ofensiva','Excluye temporalmente a un jugador de la ronda actual; regresa en la siguiente.',4,true),
  ('escudo','Escudo','defensiva','Bloquea un ataque dirigido contra quien la activa.',7,true),
  ('congelar_reloj','Congelar reloj','defensiva','Congela los relojes durante 15 segundos.',5,true),
  ('a_toda_velocidad','A toda velocidad','ofensiva','Reduce 10 segundos del tiempo individual del siguiente jugador, sin bajar de 1 segundo.',8,true),
  ('intercambio','Intercambio','estrategica','Intercambia dos posiciones de la secuencia de circulación.',4,true),
  ('segunda_oportunidad','Segunda oportunidad','defensiva','Permite un intento adicional tras dos respuestas incorrectas.',5,true),
  ('azar','Azar','estrategica','Activa un efecto sorpresa entre los resultados permitidos del juego.',6,true),
  ('reflejo','Reflejo','defensiva','Devuelve al atacante el siguiente ataque dirigido permitido, sin crear ciclos.',4,true),
  ('robo_de_carta','Robo de carta','ofensiva','Toma una carta disponible de otro jugador, respetando el máximo de mano.',7,true),
  ('salvavidas','Salvavidas','defensiva','Evita una eliminación por explosión una sola vez; no bloquea ataques dirigidos.',6,true),
  ('doble_recompensa','Doble recompensa','estrategica','Duplica los puntos internos de la próxima participación válida, nunca los puntos KINGO finales.',4,true),
  ('invisibilidad','Invisibilidad','defensiva','Impide recibir ataques dirigidos durante 30 segundos.',5,true),
  ('revolucion','Revolución','estrategica','Genera una nueva secuencia aleatoria de jugadores activos.',4,true),
  ('regalo_sorpresa','Regalo sorpresa','estrategica','Entrega una carta adicional si hay espacio en la mano.',6,true),
  ('silencio','Silencio','ofensiva','Impide que el objetivo utilice tarjetas durante su siguiente turno.',6,true)
on conflict (clave) do update set
  nombre=excluded.nombre,
  categoria=excluded.categoria,
  descripcion=excluded.descripcion,
  peso=excluded.peso,
  activa=excluded.activa;

create table if not exists public.papa_caliente_tarjetas_inventario (
  id uuid primary key default gen_random_uuid(),
  sala_id uuid not null,
  jugador_cedula text not null,
  tarjeta_clave text not null references public.papa_caliente_tarjetas_catalogo(clave),
  ronda_asignada integer not null check (ronda_asignada >= 1),
  origen text not null check (origen in ('inicial','ronda','regalo','robo')),
  estado text not null default 'disponible'
    check (estado in ('disponible','usada','transferida','expirada')),
  asignada_en timestamptz not null default clock_timestamp(),
  usada_en timestamptz,
  constraint papa_caliente_tarjetas_inventario_jugador_fk
    foreign key (sala_id,jugador_cedula)
    references public.papa_caliente_jugadores(sala_id,cedula) on delete cascade
);

create index if not exists papa_caliente_tarjetas_inventario_propietario_idx
  on public.papa_caliente_tarjetas_inventario(sala_id,jugador_cedula,estado,asignada_en);

create table if not exists public.papa_caliente_tarjetas_eventos (
  id bigint generated always as identity primary key,
  sala_id uuid not null references public.papa_caliente_salas(id) on delete cascade,
  jugador_cedula text not null,
  tarjeta_clave text references public.papa_caliente_tarjetas_catalogo(clave),
  ronda integer not null check (ronda >= 1),
  tipo_evento text not null,
  datos jsonb not null default '{}'::jsonb,
  creado_en timestamptz not null default clock_timestamp(),
  constraint papa_caliente_tarjetas_eventos_jugador_fk
    foreign key (sala_id,jugador_cedula)
    references public.papa_caliente_jugadores(sala_id,cedula) on delete cascade
);

create unique index if not exists papa_caliente_tarjetas_eventos_reparto_unico_idx
  on public.papa_caliente_tarjetas_eventos(sala_id,jugador_cedula,ronda,tipo_evento)
  where tipo_evento in ('reparto_inicial','reparto_ronda');

alter table public.papa_caliente_tarjetas_catalogo enable row level security;
alter table public.papa_caliente_tarjetas_inventario enable row level security;
alter table public.papa_caliente_tarjetas_eventos enable row level security;

revoke all on public.papa_caliente_tarjetas_catalogo from public, anon, authenticated;
revoke all on public.papa_caliente_tarjetas_inventario from public, anon, authenticated;
revoke all on public.papa_caliente_tarjetas_eventos from public, anon, authenticated;

create or replace function public.papa_caliente__tarjetas_repartir(
  p_sala uuid,
  p_jugador text,
  p_ronda integer,
  p_origen text,
  p_cantidad integer
)
returns void
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $function$
declare
  v_config jsonb;
  v_hand integer;
  v_slots integer;
  v_quantity integer;
  v_key text;
  v_selected text[] := array[]::text[];
  v_keys jsonb := '[]'::jsonb;
  v_i integer;
  v_weight_total numeric;
  v_roll numeric;
begin
  if p_origen not in ('inicial','ronda') or p_cantidad < 1 then
    raise exception 'Parámetros de reparto inválidos';
  end if;

  perform pg_advisory_xact_lock(hashtext(p_sala::text),hashtext(p_jugador));

  select tarjetas_config into v_config
  from public.papa_caliente_salas
  where id=p_sala and tarjetas_habilitadas and estado='jugando';

  if not found then return; end if;

  if not exists (
    select 1 from public.papa_caliente_jugadores
    where sala_id=p_sala and cedula=p_jugador and estado='activo'
  ) then return; end if;

  if p_origen='inicial' then
    if exists (
      select 1 from public.papa_caliente_tarjetas_eventos
      where sala_id=p_sala and jugador_cedula=p_jugador
        and ronda=1 and tipo_evento='reparto_inicial'
    ) then return; end if;
  else
    if exists (
      select 1 from public.papa_caliente_tarjetas_eventos
      where sala_id=p_sala and jugador_cedula=p_jugador
        and ronda=p_ronda and tipo_evento='reparto_ronda'
    ) then return; end if;
  end if;

  select count(*) into v_hand
  from public.papa_caliente_tarjetas_inventario
  where sala_id=p_sala and jugador_cedula=p_jugador and estado='disponible';

  v_slots := greatest(0,3-v_hand);
  v_quantity := least(p_cantidad,v_slots);

  for v_i in 1..v_quantity loop
    select coalesce(sum(
      case
        when (v_config->'pesos'->>c.clave) ~ '^[0-9]+([.][0-9]+)?$'
          then greatest(0,(v_config->'pesos'->>c.clave)::numeric)
        else c.peso::numeric
      end
    ),0)
    into v_weight_total
    from public.papa_caliente_tarjetas_catalogo c
    where c.activa
      and not (c.clave=any(v_selected))
      and (
        jsonb_typeof(v_config->'habilitadas') is distinct from 'array'
        or c.clave in (
          select jsonb_array_elements_text(v_config->'habilitadas')
        )
      );

    if v_weight_total<=0 then exit; end if;

    v_roll := (random()*v_weight_total::double precision)::numeric;

    select x.clave into v_key
    from (
      select c.clave,
        sum(
          case
            when (v_config->'pesos'->>c.clave) ~ '^[0-9]+([.][0-9]+)?$'
              then greatest(0,(v_config->'pesos'->>c.clave)::numeric)
            else c.peso::numeric
          end
        ) over (order by c.clave) as acumulado
      from public.papa_caliente_tarjetas_catalogo c
      where c.activa
        and not (c.clave=any(v_selected))
        and (
          jsonb_typeof(v_config->'habilitadas') is distinct from 'array'
          or c.clave in (
            select jsonb_array_elements_text(v_config->'habilitadas')
          )
        )
    ) x
    where x.acumulado>v_roll
    order by x.acumulado
    limit 1;

    exit when v_key is null;

    insert into public.papa_caliente_tarjetas_inventario
      (sala_id,jugador_cedula,tarjeta_clave,ronda_asignada,origen)
    values (p_sala,p_jugador,v_key,p_ronda,p_origen);

    v_selected := array_append(v_selected,v_key);
    v_keys := v_keys || jsonb_build_array(v_key);
    v_key := null;
  end loop;

  insert into public.papa_caliente_tarjetas_eventos
    (sala_id,jugador_cedula,ronda,tipo_evento,datos)
  values (
    p_sala,p_jugador,p_ronda,
    case when p_origen='inicial' then 'reparto_inicial' else 'reparto_ronda' end,
    jsonb_build_object('cantidad',jsonb_array_length(v_keys),'tarjetas',v_keys)
  );
end;
$function$;

create or replace function public.papa_caliente__tarjetas_repartir_trigger()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $function$
declare
  v_player record;
begin
  if new.estado<>'jugando' or not coalesce(new.tarjetas_habilitadas,false) then
    return new;
  end if;

  if old.estado='lobby' and new.estado='jugando' then
    for v_player in
      select cedula
      from public.papa_caliente_jugadores
      where sala_id=new.id and estado='activo'
      order by unido_en,cedula
    loop
      perform public.papa_caliente__tarjetas_repartir(
        new.id,v_player.cedula,1,'inicial',3
      );
    end loop;
  elsif old.estado='jugando' and new.estado='jugando' and new.ronda>old.ronda then
    for v_player in
      select cedula
      from public.papa_caliente_jugadores
      where sala_id=new.id and estado='activo'
      order by unido_en,cedula
    loop
      perform public.papa_caliente__tarjetas_repartir(
        new.id,v_player.cedula,new.ronda,'ronda',1
      );
    end loop;
  end if;

  return new;
end;
$function$;

drop trigger if exists papa_caliente_tarjetas_reparto_trigger
  on public.papa_caliente_salas;

create trigger papa_caliente_tarjetas_reparto_trigger
after update of estado,ronda on public.papa_caliente_salas
for each row
when (old.estado is distinct from new.estado or old.ronda is distinct from new.ronda)
execute function public.papa_caliente__tarjetas_repartir_trigger();

create or replace function public.papa_caliente_tarjetas_configurar(
  p_ced text,
  p_clave text,
  p_sala uuid,
  p_habilitadas boolean
)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $function$
declare
  s public.papa_caliente_salas%rowtype;
begin
  perform public._user(p_ced,p_clave);

  select * into s
  from public.papa_caliente_salas
  where id=p_sala
  for update;

  if not found or s.anfitrion_cedula<>p_ced then
    raise exception 'Solo el anfitrión puede configurar las tarjetas';
  end if;
  if s.estado<>'lobby' then
    raise exception 'Las tarjetas solo se pueden activar o desactivar antes de iniciar la partida';
  end if;

  update public.papa_caliente_salas
  set tarjetas_habilitadas=coalesce(p_habilitadas,false)
  where id=p_sala;

  return jsonb_build_object(
    'guardado',true,
    'tarjetas_habilitadas',coalesce(p_habilitadas,false)
  );
end;
$function$;

create or replace function public.papa_caliente_tarjetas_estado(
  p_ced text,
  p_clave text,
  p_sala uuid
)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $function$
declare
  v_enabled boolean;
begin
  perform public._user(p_ced,p_clave);

  select tarjetas_habilitadas into v_enabled
  from public.papa_caliente_salas
  where id=p_sala
    and exists (
      select 1 from public.papa_caliente_jugadores
      where sala_id=p_sala and cedula=p_ced
    );

  if not found then
    raise exception 'No tienes acceso a esta sala';
  end if;

  return jsonb_build_object(
    'habilitadas',coalesce(v_enabled,false),
    'maximo_mano',3,
    'cartas',case when coalesce(v_enabled,false) then (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',i.id,
        'clave',i.tarjeta_clave,
        'nombre',c.nombre,
        'categoria',c.categoria,
        'descripcion',c.descripcion,
        'estado',i.estado,
        'origen',i.origen,
        'ronda',i.ronda_asignada,
        'asignada_en',i.asignada_en,
        'usada_en',i.usada_en
      ) order by i.asignada_en,i.id),'[]'::jsonb)
      from public.papa_caliente_tarjetas_inventario i
      join public.papa_caliente_tarjetas_catalogo c on c.clave=i.tarjeta_clave
      where i.sala_id=p_sala and i.jugador_cedula=p_ced
        and i.estado in ('disponible','usada')
    ) else '[]'::jsonb end
  );
end;
$function$;

revoke all on function public.papa_caliente__tarjetas_repartir(uuid,text,integer,text,integer) from public, anon, authenticated;
revoke all on function public.papa_caliente__tarjetas_repartir_trigger() from public, anon, authenticated;
revoke all on function public.papa_caliente_tarjetas_configurar(text,text,uuid,boolean) from public, anon, authenticated;
revoke all on function public.papa_caliente_tarjetas_estado(text,text,uuid) from public, anon, authenticated;

grant execute on function public.papa_caliente_tarjetas_configurar(text,text,uuid,boolean) to anon, authenticated;
grant execute on function public.papa_caliente_tarjetas_estado(text,text,uuid) to anon, authenticated;

commit;
