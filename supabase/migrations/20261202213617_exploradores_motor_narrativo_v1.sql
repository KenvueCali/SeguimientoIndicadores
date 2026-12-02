-- Exploradores LATAM: motor narrativo independiente v1
-- No modifica el ranking ni las tablas de retos tradicionales.

create table if not exists public.game_worlds (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  name text not null,
  description text not null default '',
  status text not null default 'draft' check (status in ('draft','published','archived')),
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.game_zones (
  id uuid primary key default gen_random_uuid(),
  world_id uuid not null references public.game_worlds(id) on delete cascade,
  slug text not null,
  name text not null,
  description text not null default '',
  scene_config jsonb not null default '{}'::jsonb,
  status text not null default 'draft' check (status in ('draft','published','archived')),
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(world_id, slug)
);

create table if not exists public.game_paths (
  id uuid primary key default gen_random_uuid(),
  zone_id uuid not null references public.game_zones(id) on delete cascade,
  path_key text not null,
  points jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  unique(zone_id, path_key)
);

create table if not exists public.game_npcs (
  id uuid primary key default gen_random_uuid(),
  zone_id uuid not null references public.game_zones(id) on delete cascade,
  slug text not null,
  name text not null,
  role text not null default '',
  description text not null default '',
  x numeric(5,2) not null default 50 check (x between 0 and 100),
  y numeric(5,2) not null default 50 check (y between 0 and 100),
  sprite_key text not null default 'traveler',
  dialogue jsonb not null default '[]'::jsonb,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique(zone_id, slug)
);

create table if not exists public.game_objects (
  id uuid primary key default gen_random_uuid(),
  zone_id uuid not null references public.game_zones(id) on delete cascade,
  slug text not null,
  name text not null,
  object_type text not null default 'inspectable',
  description text not null default '',
  x numeric(5,2) not null default 50 check (x between 0 and 100),
  y numeric(5,2) not null default 50 check (y between 0 and 100),
  interaction jsonb not null default '{}'::jsonb,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique(zone_id, slug)
);

create table if not exists public.game_dialogues (
  id uuid primary key default gen_random_uuid(),
  npc_id uuid not null references public.game_npcs(id) on delete cascade,
  dialogue_key text not null,
  content jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  unique(npc_id, dialogue_key)
);

create table if not exists public.game_missions (
  id uuid primary key default gen_random_uuid(),
  zone_id uuid not null references public.game_zones(id) on delete cascade,
  npc_id uuid references public.game_npcs(id) on delete set null,
  slug text not null,
  title text not null,
  summary text not null default '',
  instructions text not null default '',
  objectives jsonb not null default '[]'::jsonb,
  hints jsonb not null default '[]'::jsonb,
  reward_points integer not null default 0 check (reward_points between 0 and 1000),
  status text not null default 'draft' check (status in ('draft','published','archived')),
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(zone_id, slug)
);

create table if not exists public.game_activities (
  id uuid primary key default gen_random_uuid(),
  zone_id uuid not null references public.game_zones(id) on delete cascade,
  slug text not null,
  title text not null,
  activity_type text not null default 'exploration',
  config jsonb not null default '{}'::jsonb,
  status text not null default 'draft' check (status in ('draft','published','archived')),
  created_at timestamptz not null default now(),
  unique(zone_id, slug)
);

create table if not exists public.game_rewards (
  id uuid primary key default gen_random_uuid(),
  mission_id uuid not null references public.game_missions(id) on delete cascade,
  reward_type text not null default 'game_points',
  amount integer not null default 0 check (amount between 0 and 1000),
  label text not null default '',
  created_at timestamptz not null default now(),
  unique(mission_id, reward_type)
);

create table if not exists public.game_user_progress (
  id uuid primary key default gen_random_uuid(),
  principal_type text not null check (principal_type in ('user','tester')),
  principal_id text not null,
  world_id uuid not null references public.game_worlds(id) on delete cascade,
  current_zone_id uuid references public.game_zones(id) on delete set null,
  player_state jsonb not null default '{}'::jsonb,
  game_points integer not null default 0 check (game_points >= 0),
  last_event_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(principal_type, principal_id, world_id)
);

create table if not exists public.game_user_missions (
  id uuid primary key default gen_random_uuid(),
  principal_type text not null check (principal_type in ('user','tester')),
  principal_id text not null,
  mission_id uuid not null references public.game_missions(id) on delete cascade,
  status text not null default 'available' check (status in ('available','active','completed')),
  objective_state jsonb not null default '{}'::jsonb,
  hints_used integer not null default 0 check (hints_used >= 0),
  accepted_at timestamptz,
  completed_at timestamptz,
  updated_at timestamptz not null default now(),
  unique(principal_type, principal_id, mission_id)
);

create table if not exists public.game_reward_history (
  id uuid primary key default gen_random_uuid(),
  principal_type text not null check (principal_type in ('user','tester')),
  principal_id text not null,
  mission_id uuid not null references public.game_missions(id) on delete cascade,
  reward_type text not null default 'game_points',
  amount integer not null default 0 check (amount >= 0),
  granted_at timestamptz not null default now(),
  unique(principal_type, principal_id, mission_id, reward_type)
);

create table if not exists public.game_event_log (
  id bigint generated always as identity primary key,
  principal_type text not null check (principal_type in ('user','tester')),
  principal_id text not null,
  world_id uuid references public.game_worlds(id) on delete set null,
  zone_id uuid references public.game_zones(id) on delete set null,
  mission_id uuid references public.game_missions(id) on delete set null,
  event_type text not null,
  event_payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists public.game_content_versions (
  id uuid primary key default gen_random_uuid(),
  world_id uuid not null references public.game_worlds(id) on delete cascade,
  version_number integer not null,
  content_snapshot jsonb not null default '{}'::jsonb,
  created_by text,
  created_at timestamptz not null default now(),
  unique(world_id, version_number)
);

create table if not exists public.game_publications (
  id uuid primary key default gen_random_uuid(),
  world_id uuid not null references public.game_worlds(id) on delete cascade,
  version_id uuid not null references public.game_content_versions(id) on delete restrict,
  status text not null default 'published' check (status in ('published','withdrawn')),
  published_by text not null,
  published_at timestamptz not null default now(),
  withdrawn_at timestamptz
);

create index if not exists game_zones_world_order_idx on public.game_zones(world_id, sort_order);
create index if not exists game_npcs_zone_active_idx on public.game_npcs(zone_id, active);
create index if not exists game_objects_zone_active_idx on public.game_objects(zone_id, active);
create index if not exists game_missions_zone_status_idx on public.game_missions(zone_id, status, sort_order);
create index if not exists game_event_principal_time_idx on public.game_event_log(principal_type, principal_id, created_at desc);

alter table public.game_worlds enable row level security;
alter table public.game_zones enable row level security;
alter table public.game_paths enable row level security;
alter table public.game_npcs enable row level security;
alter table public.game_objects enable row level security;
alter table public.game_dialogues enable row level security;
alter table public.game_missions enable row level security;
alter table public.game_activities enable row level security;
alter table public.game_rewards enable row level security;
alter table public.game_user_progress enable row level security;
alter table public.game_user_missions enable row level security;
alter table public.game_reward_history enable row level security;
alter table public.game_event_log enable row level security;
alter table public.game_content_versions enable row level security;
alter table public.game_publications enable row level security;

revoke all on public.game_worlds, public.game_zones, public.game_paths, public.game_npcs,
 public.game_objects, public.game_dialogues, public.game_missions, public.game_activities,
 public.game_rewards, public.game_user_progress, public.game_user_missions,
 public.game_reward_history, public.game_event_log, public.game_content_versions,
 public.game_publications from anon, authenticated;

-- Seed de contenido inicial: permanece en borrador y no es visible a usuarios normales.
insert into public.game_worlds(slug,name,description,status,sort_order)
values ('exploradores-latam','Exploradores LATAM','Una aventura por escenarios de Latinoamérica.','draft',10)
on conflict (slug) do nothing;

with w as (select id from public.game_worlds where slug='exploradores-latam')
insert into public.game_zones(world_id,slug,name,description,scene_config,status,sort_order)
select w.id,v.slug,v.name,v.description,v.config,'draft',v.ord
from w cross join (values
 ('plaza-central','Plaza Central','Punto de encuentro y preparación de los exploradores.',
  '{"theme":"plaza","camera":"fixed","projection":"isometric","ambient":"birds","spawn":{"x":50,"y":76}}'::jsonb,1),
 ('selva-secretos','Selva de los Secretos','Un sendero de pistas, naturaleza y hallazgos por descubrir.',
  '{"theme":"jungle","camera":"fixed","projection":"isometric","ambient":"jungle","spawn":{"x":14,"y":82}}'::jsonb,2)
) as v(slug,name,description,config,ord)
on conflict (world_id,slug) do nothing;

with z as (select id,slug from public.game_zones where slug in ('plaza-central','selva-secretos'))
insert into public.game_npcs(zone_id,slug,name,role,description,x,y,sprite_key,dialogue)
select z.id,v.slug,v.name,v.role,v.description,v.x,v.y,v.sprite,v.dialogue
from z join (values
 ('plaza-central','luna-guia','Luna','Guía exploradora','Te orienta y explica cómo comenzar.',35::numeric,48::numeric,'guide',
  '[{"text":"¡Hola, explorador! Esta plaza es nuestro punto de partida.","mood":"happy"},{"text":"Habla con los personajes y revisa los objetos. Cada interacción puede darte una pista para tu misión.","mood":"helpful"}]'::jsonb),
 ('plaza-central','tomas-cartografo','Tomás','Cartógrafo','Conoce los caminos y las zonas por explorar.',68::numeric,43::numeric,'cartographer',
  '[{"text":"Estoy trazando rutas seguras. La Selva de los Secretos ya está en el mapa, pero aún guarda misterios.","mood":"thinking"}]'::jsonb),
 ('selva-secretos','taita-yari','Taita Yari','Guardián de la selva','Conoce las señales del bosque.',30::numeric,52::numeric,'elder',
  '[{"text":"Bienvenido a la selva. Observa con calma: las respuestas están en los detalles.","mood":"wise"},{"text":"Primero debemos reconocer las señales del sendero. ¿Ves la piedra tallada junto al río?","mood":"helpful"}]'::jsonb)
) as v(zone_slug,slug,name,role,description,x,y,sprite,dialogue) on z.slug=v.zone_slug
on conflict(zone_id,slug) do nothing;

with z as (select id,slug from public.game_zones where slug in ('plaza-central','selva-secretos'))
insert into public.game_objects(zone_id,slug,name,object_type,description,x,y,interaction)
select z.id,v.slug,v.name,v.kind,v.description,v.x,v.y,v.interaction
from z join (values
 ('plaza-central','tablon-aventuras','Tablón de aventuras','mission_board','Un tablón con las expediciones disponibles.',51::numeric,38::numeric,'{"action":"open_missions"}'::jsonb),
 ('plaza-central','brujula-antigua','Brújula antigua','inspectable','Una brújula que apunta hacia el próximo destino.',80::numeric,69::numeric,'{"message":"La aguja señala hacia el este, donde comienza el sendero de la selva."}'::jsonb),
 ('selva-secretos','piedra-tallada','Piedra tallada','mission_objective','Una piedra con un símbolo de hojas y agua.',62::numeric,58::numeric,'{"message":"El símbolo parece representar el cauce del río y tres hojas."}'::jsonb),
 ('selva-secretos','orquidea-azul','Orquídea azul','collectible','Una flor azul poco común crece junto al sendero.',78::numeric,39::numeric,'{"message":"La orquídea conserva pequeñas gotas de rocío."}'::jsonb)
) as v(zone_slug,slug,name,kind,description,x,y,interaction) on z.slug=v.zone_slug
on conflict(zone_id,slug) do nothing;

with z as (select id,slug from public.game_zones where slug='selva-secretos'),
n as (select id from public.game_npcs where slug='taita-yari')
insert into public.game_missions(zone_id,npc_id,slug,title,summary,instructions,objectives,hints,reward_points,status,sort_order)
select z.id,n.id,'rastros-del-rio','Los rastros del río',
 'Descubre qué señal dejó el río en la piedra antigua.',
 'Habla con Taita Yari y examina la piedra tallada para interpretar el símbolo.',
 '[{"id":"hablar-taita","type":"talk_npc","target":"taita-yari","label":"Habla con Taita Yari"},{"id":"examinar-piedra","type":"inspect_object","target":"piedra-tallada","label":"Examina la piedra tallada"}]'::jsonb,
 '[{"text":"Busca a Taita Yari cerca del sendero principal.","cost":0},{"text":"La piedra tallada está al este del claro, junto al cauce.","cost":0},{"text":"El símbolo combina agua y hojas; observa lo que rodea la piedra.","cost":0}]'::jsonb,
 10,'draft',1
from z,n
on conflict(zone_id,slug) do nothing;

insert into public.game_rewards(mission_id,reward_type,amount,label)
select id,'game_points',10,'Explorador del río'
from public.game_missions where slug='rastros-del-rio'
on conflict(mission_id,reward_type) do nothing;

create or replace function public._game_principal_user(p_ced text,p_clave text)
returns text language plpgsql security definer set search_path=public,extensions as $$
declare v_ced text;
begin
  v_ced:=public._explorador_usuario_cedula(p_ced,p_clave);
  return v_ced;
end $$;

create or replace function public._game_principal_tester(p_token text)
returns text language plpgsql security definer set search_path=public,extensions as $$
declare v_ced text;
begin
  v_ced:=public._explorador_tester_cedula(p_token);
  if v_ced is null then raise exception 'La sesión de prueba venció. Ingresa nuevamente'; end if;
  return v_ced;
end $$;

create or replace function public._game_state(p_principal_type text,p_principal_id text,p_preview boolean default false)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_world public.game_worlds%rowtype; v_progress public.game_user_progress%rowtype; v_result jsonb;
begin
  select * into v_world from public.game_worlds
   where slug='exploradores-latam' and (status='published' or p_preview)
   order by sort_order limit 1;
  if v_world.id is null then
    return jsonb_build_object('available',false,'message','La aventura todavía no está publicada.');
  end if;
  insert into public.game_user_progress(principal_type,principal_id,world_id,current_zone_id)
  values(p_principal_type,p_principal_id,v_world.id,
    (select id from public.game_zones where world_id=v_world.id and status='published' order by sort_order limit 1))
  on conflict(principal_type,principal_id,world_id) do nothing;
  select * into v_progress from public.game_user_progress
   where principal_type=p_principal_type and principal_id=p_principal_id and world_id=v_world.id;
  select jsonb_build_object(
    'available',true,'world',to_jsonb(v_world),
    'zones',coalesce((select jsonb_agg(jsonb_build_object(
      'id',z.id,'slug',z.slug,'name',z.name,'description',z.description,
      'scene_config',z.scene_config,'sort_order',z.sort_order,
      'npcs',coalesce((select jsonb_agg(jsonb_build_object('id',n.id,'slug',n.slug,'name',n.name,'role',n.role,'description',n.description,'x',n.x,'y',n.y,'sprite_key',n.sprite_key,'dialogue',n.dialogue) order by n.name) from public.game_npcs n where n.zone_id=z.id and n.active),'[]'::jsonb),
      'objects',coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'slug',o.slug,'name',o.name,'object_type',o.object_type,'description',o.description,'x',o.x,'y',o.y,'interaction',o.interaction) order by o.name) from public.game_objects o where o.zone_id=z.id and o.active),'[]'::jsonb),
      'missions',coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'slug',m.slug,'npc_id',m.npc_id,'title',m.title,'summary',m.summary,'instructions',m.instructions,'objectives',m.objectives,'hints',m.hints,'reward_points',m.reward_points,'sort_order',m.sort_order) order by m.sort_order) from public.game_missions m where m.zone_id=z.id and m.status='published' or (p_preview and m.zone_id=z.id and m.status='draft')),'[]'::jsonb)
    ) order by z.sort_order) from public.game_zones z where z.world_id=v_world.id and (z.status='published' or p_preview)),'[]'::jsonb),
    'progress',jsonb_build_object('current_zone_id',v_progress.current_zone_id,'player_state',v_progress.player_state,'game_points',v_progress.game_points),
    'missions',coalesce((select jsonb_agg(jsonb_build_object('mission_id',um.mission_id,'status',um.status,'objective_state',um.objective_state,'hints_used',um.hints_used,'accepted_at',um.accepted_at,'completed_at',um.completed_at)) from public.game_user_missions um join public.game_missions m on m.id=um.mission_id where um.principal_type=p_principal_type and um.principal_id=p_principal_id),'[]'::jsonb),
    'rewards',coalesce((select jsonb_agg(jsonb_build_object('mission_id',rh.mission_id,'amount',rh.amount,'label',rw.label,'granted_at',rh.granted_at)) from public.game_reward_history rh left join public.game_rewards rw on rw.mission_id=rh.mission_id and rw.reward_type=rh.reward_type where rh.principal_type=p_principal_type and rh.principal_id=p_principal_id),'[]'::jsonb)
  ) into v_result;
  return v_result;
end $$;

create or replace function public.game_state_user(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_ced text;
begin
  v_ced:=public._game_principal_user(p_ced,p_clave);
  return public._game_state('user',v_ced,false);
end $$;

create or replace function public.game_state_tester(p_token text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_ced text;
begin
  v_ced:=public._game_principal_tester(p_token);
  return public._game_state('tester',v_ced,true);
end $$;

create or replace function public._game_record_event(p_type text,p_id text,p_event text,p_mission_id uuid,p_objective_id text,p_target_slug text,p_zone_slug text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare
  v_world public.game_worlds%rowtype; v_zone public.game_zones%rowtype;
  v_mission public.game_missions%rowtype; v_um public.game_user_missions%rowtype;
  v_objective jsonb; v_all integer; v_done integer; v_reward integer:=0; v_new_reward boolean:=false;
begin
  select * into v_world from public.game_worlds where slug='exploradores-latam';
  if v_world.id is null then raise exception 'Aventura no disponible'; end if;
  select * into v_zone from public.game_zones where world_id=v_world.id and slug=v_zone_slug
    and (status='published' or p_type='tester');
  if v_zone.id is null then raise exception 'Zona no disponible'; end if;

  if p_event='mission_accept' then
    select * into v_mission from public.game_missions
     where id=p_mission_id and zone_id=v_zone.id
       and (status='published' or p_type='tester');
    if v_mission.id is null then raise exception 'Misión no disponible'; end if;
    insert into public.game_user_missions(principal_type,principal_id,mission_id,status,accepted_at)
    values(p_type,p_id,p_mission_id,'active',now())
    on conflict(principal_type,principal_id,mission_id)
    do update set status=case when game_user_missions.status='completed' then 'completed' else 'active' end,
      accepted_at=coalesce(game_user_missions.accepted_at,now()),updated_at=now();
    insert into public.game_event_log(principal_type,principal_id,world_id,zone_id,mission_id,event_type)
    values(p_type,p_id,v_world.id,v_zone.id,p_mission_id,p_event);
  elsif p_event='objective_complete' then
    select * into v_mission from public.game_missions where id=p_mission_id and zone_id=v_zone.id
      and (status='published' or p_type='tester');
    select * into v_um from public.game_user_missions where principal_type=p_type and principal_id=p_id and mission_id=p_mission_id for update;
    if v_mission.id is null or v_um.id is null or v_um.status<>'active' then raise exception 'Primero debes aceptar esta misión'; end if;
    select elem into v_objective from jsonb_array_elements(v_mission.objectives) elem
      where elem->>'id'=p_objective_id and elem->>'target'=p_target_slug limit 1;
    if v_objective is null then raise exception 'Objetivo no válido para esta misión'; end if;
    if v_objective->>'type'='talk_npc' and not exists(select 1 from public.game_npcs where zone_id=v_zone.id and slug=p_target_slug and active) then raise exception 'Personaje no válido'; end if;
    if v_objective->>'type'='inspect_object' and not exists(select 1 from public.game_objects where zone_id=v_zone.id and slug=p_target_slug and active) then raise exception 'Objeto no válido'; end if;
    update public.game_user_missions set objective_state=jsonb_set(objective_state,array[p_objective_id],'true'::jsonb,true),updated_at=now()
      where id=v_um.id;
    select count(*) into v_all from jsonb_array_elements(v_mission.objectives);
    select count(*) into v_done from jsonb_array_elements(v_mission.objectives) e
      where coalesce((select (um.objective_state->>(e->>'id'))::boolean from public.game_user_missions um where um.id=v_um.id),false);
    if v_all>0 and v_done>=v_all then
      update public.game_user_missions set status='completed',completed_at=coalesce(completed_at,now()),updated_at=now() where id=v_um.id;
      select coalesce(amount,v_mission.reward_points) into v_reward from public.game_rewards where mission_id=v_mission.id and reward_type='game_points';
      if not found then v_reward:=v_mission.reward_points; end if;
      insert into public.game_reward_history(principal_type,principal_id,mission_id,reward_type,amount)
      values(p_type,p_id,v_mission.id,'game_points',v_reward)
      on conflict(principal_type,principal_id,mission_id,reward_type) do nothing;
      v_new_reward:=found;
      if v_new_reward then
        update public.game_user_progress set game_points=game_points+v_reward,updated_at=now(),last_event_at=now()
         where principal_type=p_type and principal_id=p_id and world_id=v_world.id;
      end if;
    end if;
    insert into public.game_event_log(principal_type,principal_id,world_id,zone_id,mission_id,event_type,event_payload)
    values(p_type,p_id,v_world.id,v_zone.id,p_mission_id,p_event,jsonb_build_object('objective_id',p_objective_id,'target',p_target_slug));
  elsif p_event='hint_used' then
    update public.game_user_missions set hints_used=hints_used+1,updated_at=now()
     where principal_type=p_type and principal_id=p_id and mission_id=p_mission_id and status='active';
    if not found then raise exception 'Acepta la misión para solicitar pistas'; end if;
    insert into public.game_event_log(principal_type,principal_id,world_id,zone_id,mission_id,event_type,event_payload)
    values(p_type,p_id,v_world.id,v_zone.id,p_mission_id,p_event);
  elsif p_event='zone_enter' then
    update public.game_user_progress set current_zone_id=v_zone.id,updated_at=now(),last_event_at=now()
     where principal_type=p_type and principal_id=p_id and world_id=v_world.id;
    insert into public.game_event_log(principal_type,principal_id,world_id,zone_id,event_type)
    values(p_type,p_id,v_world.id,v_zone.id,p_event);
  else
    raise exception 'Evento no reconocido';
  end if;
  return public._game_state(p_type,p_id,p_type='tester');
end $$;

create or replace function public.game_record_event_user(p_ced text,p_clave text,p_event text,p_mission_id uuid default null,p_objective_id text default null,p_target_slug text default null,p_zone_slug text default 'plaza-central')
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_ced text;
begin
  v_ced:=public._game_principal_user(p_ced,p_clave);
  return public._game_record_event('user',v_ced,p_event,p_mission_id,p_objective_id,p_target_slug,p_zone_slug);
end $$;

create or replace function public.game_record_event_tester(p_token text,p_event text,p_mission_id uuid default null,p_objective_id text default null,p_target_slug text default null,p_zone_slug text default 'plaza-central')
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_ced text;
begin
  v_ced:=public._game_principal_tester(p_token);
  return public._game_record_event('tester',v_ced,p_event,p_mission_id,p_objective_id,p_target_slug,p_zone_slug);
end $$;

create or replace function public.game_admin_publish(p_admin text,p_world_slug text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_world public.game_worlds%rowtype; v_version integer; v_version_id uuid; v_snapshot jsonb;
begin
  perform public._admin(p_admin);
  select * into v_world from public.game_worlds where slug=p_world_slug for update;
  if v_world.id is null then raise exception 'Mundo no encontrado'; end if;
  if not exists(select 1 from public.game_zones where world_id=v_world.id and status='draft')
     and not exists(select 1 from public.game_missions m join public.game_zones z on z.id=m.zone_id where z.world_id=v_world.id and m.status='draft') then
    raise exception 'No hay contenido en borrador para revisar';
  end if;
  update public.game_zones set status='published',updated_at=now() where world_id=v_world.id and status='draft';
  update public.game_missions set status='published',updated_at=now() where zone_id in(select id from public.game_zones where world_id=v_world.id and status='published') and status='draft';
  update public.game_worlds set status='published',updated_at=now() where id=v_world.id;
  select coalesce(max(version_number),0)+1 into v_version from public.game_content_versions where world_id=v_world.id;
  select jsonb_build_object('world',to_jsonb(w),
    'zones',(select jsonb_agg(to_jsonb(z)) from public.game_zones z where z.world_id=w.id),
    'npcs',(select jsonb_agg(to_jsonb(n)) from public.game_npcs n join public.game_zones z on z.id=n.zone_id where z.world_id=w.id),
    'objects',(select jsonb_agg(to_jsonb(o)) from public.game_objects o join public.game_zones z on z.id=o.zone_id where z.world_id=w.id),
    'missions',(select jsonb_agg(to_jsonb(m)) from public.game_missions m join public.game_zones z on z.id=m.zone_id where z.world_id=w.id)
  ) into v_snapshot from public.game_worlds w where w.id=v_world.id;
  insert into public.game_content_versions(world_id,version_number,content_snapshot,created_by)
  values(v_world.id,v_version,v_snapshot,p_admin) returning id into v_version_id;
  insert into public.game_publications(world_id,version_id,published_by) values(v_world.id,v_version_id,p_admin);
  return jsonb_build_object('published',true,'version',v_version,'version_id',v_version_id);
end $$;

revoke all on function public._game_principal_user(text,text) from public,anon,authenticated;
revoke all on function public._game_principal_tester(text) from public,anon,authenticated;
revoke all on function public._game_state(text,text,boolean) from public,anon,authenticated;
revoke all on function public._game_record_event(text,text,text,uuid,text,text,text) from public,anon,authenticated;
revoke all on function public.game_state_user(text,text) from public,anon,authenticated;
revoke all on function public.game_state_tester(text) from public,anon,authenticated;
revoke all on function public.game_record_event_user(text,text,text,uuid,text,text,text) from public,anon,authenticated;
revoke all on function public.game_record_event_tester(text,text,uuid,text,text,text) from public,anon,authenticated;
revoke all on function public.game_admin_publish(text,text) from public,anon,authenticated;
grant execute on function public.game_state_user(text,text) to anon,authenticated;
grant execute on function public.game_state_tester(text) to anon,authenticated;
grant execute on function public.game_record_event_user(text,text,text,uuid,text,text,text) to anon,authenticated;
grant execute on function public.game_record_event_tester(text,text,uuid,text,text,text) to anon,authenticated;
grant execute on function public.game_admin_publish(text,text) to anon,authenticated;
