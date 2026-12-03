-- Flappy Bird Kenvue: mundos por marca, niveles configurables y progreso persistente.
create table if not exists public.sala_juegos_mundos (
  id uuid primary key default gen_random_uuid(),
  nombre text not null check (length(trim(nombre)) between 2 and 60),
  marca text not null check (length(trim(marca)) between 2 and 60),
  descripcion text not null default '',
  orden integer not null check (orden > 0),
  portada_data text not null default '',
  fondo_data text not null default '',
  activa boolean not null default true,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  unique (orden)
);

create table if not exists public.sala_juegos_etapas (
  id uuid primary key default gen_random_uuid(),
  mundo_id uuid not null references public.sala_juegos_mundos(id) on delete restrict,
  nombre text not null check (length(trim(nombre)) between 2 and 60),
  orden integer not null check (orden > 0),
  puntaje_objetivo integer not null check (puntaje_objetivo between 1 and 500),
  dificultad text not null default 'media' check (dificultad in ('facil','media','dificil')),
  velocidad numeric(4,2) not null default 1 check (velocidad between 0.7 and 2.5),
  espacio_obstaculos integer not null default 154 check (espacio_obstaculos between 90 and 220),
  activa boolean not null default true,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  unique (mundo_id, orden)
);

create table if not exists public.sala_juegos_progreso_mundos (
  cedula text not null references public.usuarios(cedula) on delete cascade,
  mundo_id uuid not null references public.sala_juegos_mundos(id) on delete restrict,
  desbloqueado_en timestamptz not null default now(),
  completado_en timestamptz,
  primary key (cedula,mundo_id)
);

create table if not exists public.sala_juegos_progreso_niveles (
  cedula text not null references public.usuarios(cedula) on delete cascade,
  nivel_id uuid not null references public.sala_juegos_etapas(id) on delete restrict,
  mejor_puntaje integer not null default 0,
  completado_en timestamptz not null default now(),
  partida_id uuid references public.sala_juegos_partidas(id) on delete set null,
  primary key (cedula,nivel_id)
);

alter table public.sala_juegos_partidas
  add column if not exists nivel_id uuid references public.sala_juegos_etapas(id) on delete set null;

create index if not exists sala_juegos_etapas_mundo_orden_idx on public.sala_juegos_etapas(mundo_id,orden);
create index if not exists sala_juegos_progreso_niveles_cedula_idx on public.sala_juegos_progreso_niveles(cedula);
create index if not exists sala_juegos_partidas_nivel_idx on public.sala_juegos_partidas(nivel_id);

alter table public.sala_juegos_mundos enable row level security;
alter table public.sala_juegos_etapas enable row level security;
alter table public.sala_juegos_progreso_mundos enable row level security;
alter table public.sala_juegos_progreso_niveles enable row level security;
revoke all on public.sala_juegos_mundos,public.sala_juegos_etapas,public.sala_juegos_progreso_mundos,public.sala_juegos_progreso_niveles from anon,authenticated;

insert into public.sala_juegos_mundos(nombre,marca,descripcion,orden)
values ('Mundo de bienvenida','Kenvue','Tu primer recorrido por el universo Kenvue.',1)
on conflict (orden) do nothing;

insert into public.sala_juegos_etapas(mundo_id,nombre,orden,puntaje_objetivo,dificultad)
select m.id,v.nombre,v.orden,v.objetivo,v.dificultad
from public.sala_juegos_mundos m
cross join (values
 ('Primer vuelo',1,5,'facil'),
 ('Explorador',2,15,'media'),
 ('Maestro del vuelo',3,25,'dificil')
) as v(nombre,orden,objetivo,dificultad)
where m.orden=1
on conflict (mundo_id,orden) do nothing;

create or replace function public._sala_juegos_registrar_nivel_completado()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare v_world uuid; v_next uuid;
begin
  if new.finalizada_en is null or new.puntaje is null or new.nivel_id is null then return new; end if;
  select e.mundo_id into v_world
  from public.sala_juegos_etapas e
  where e.id=new.nivel_id and e.activa and new.puntaje>=e.puntaje_objetivo;
  if v_world is null then return new; end if;

  insert into public.sala_juegos_progreso_niveles(cedula,nivel_id,mejor_puntaje,partida_id)
  values(new.cedula,new.nivel_id,new.puntaje,new.id)
  on conflict(cedula,nivel_id) do update
    set mejor_puntaje=greatest(public.sala_juegos_progreso_niveles.mejor_puntaje,excluded.mejor_puntaje);

  if not exists (
    select 1 from public.sala_juegos_etapas e
    where e.mundo_id=v_world and e.activa
      and not exists(select 1 from public.sala_juegos_progreso_niveles p where p.cedula=new.cedula and p.nivel_id=e.id)
  ) then
    insert into public.sala_juegos_progreso_mundos(cedula,mundo_id,completado_en)
    values(new.cedula,v_world,now())
    on conflict(cedula,mundo_id) do update set completado_en=coalesce(public.sala_juegos_progreso_mundos.completado_en,excluded.completado_en);
    select m.id into v_next from public.sala_juegos_mundos m
    where m.activa and m.orden>(select orden from public.sala_juegos_mundos where id=v_world)
    order by m.orden limit 1;
    if v_next is not null then
      insert into public.sala_juegos_progreso_mundos(cedula,mundo_id)
      values(new.cedula,v_next) on conflict(cedula,mundo_id) do nothing;
    end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists sala_juegos_partida_completa_nivel on public.sala_juegos_partidas;
create trigger sala_juegos_partida_completa_nivel
after update of finalizada_en on public.sala_juegos_partidas
for each row when (old.finalizada_en is null and new.finalizada_en is not null)
execute function public._sala_juegos_registrar_nivel_completado();
revoke all on function public._sala_juegos_registrar_nivel_completado() from public,anon,authenticated;

create or replace function public.sala_juegos_mundos_usuario(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path to public,extensions as $function$
declare v_first uuid;
begin
  perform public._user(p_ced,p_clave);
  select id into v_first from public.sala_juegos_mundos where activa order by orden limit 1;
  if v_first is not null then
    insert into public.sala_juegos_progreso_mundos(cedula,mundo_id)
    values(p_ced,v_first) on conflict(cedula,mundo_id) do nothing;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id',m.id,'name',m.nombre,'brand',m.marca,'description',m.descripcion,'order',m.orden,
      'cover',m.portada_data,'background',m.fondo_data,
      'unlocked',wp.mundo_id is not null,'completed',wp.completado_en is not null,
      'levels',coalesce((
        select jsonb_agg(jsonb_build_object(
          'id',e.id,'name',e.nombre,'order',e.orden,'target',e.puntaje_objetivo,
          'difficulty',e.dificultad,'speed',e.velocidad,'gap',e.espacio_obstaculos,
          'completed',p.nivel_id is not null,
          'unlocked',(wp.mundo_id is not null and (
            wp.completado_en is not null or not exists(
              select 1 from public.sala_juegos_etapas prev
              where prev.mundo_id=m.id and prev.activa and prev.orden<e.orden
                and not exists(select 1 from public.sala_juegos_progreso_niveles pp where pp.cedula=p_ced and pp.nivel_id=prev.id)
            )
          ))
        ) order by e.orden)
        from public.sala_juegos_etapas e
        left join public.sala_juegos_progreso_niveles p on p.cedula=p_ced and p.nivel_id=e.id
        where e.mundo_id=m.id and e.activa
      ),'[]'::jsonb)
    ) order by m.orden)
    from public.sala_juegos_mundos m
    left join public.sala_juegos_progreso_mundos wp on wp.cedula=p_ced and wp.mundo_id=m.id
    where m.activa
  ),'[]'::jsonb);
end;$function$;

create or replace function public.sala_juegos_mundos_admin_estado(p_admin text)
returns jsonb language plpgsql security definer set search_path to public,extensions as $function$
begin
  perform public._admin(p_admin);
  return coalesce((select jsonb_agg(jsonb_build_object(
    'id',m.id,'name',m.nombre,'brand',m.marca,'description',m.descripcion,'order',m.orden,
    'cover',m.portada_data,'background',m.fondo_data,'active',m.activa,
    'levels',coalesce((select jsonb_agg(jsonb_build_object(
      'id',e.id,'name',e.nombre,'order',e.orden,'target',e.puntaje_objetivo,
      'difficulty',e.dificultad,'speed',e.velocidad,'gap',e.espacio_obstaculos,'active',e.activa
    ) order by e.orden) from public.sala_juegos_etapas e where e.mundo_id=m.id),'[]'::jsonb)
  ) order by m.orden) from public.sala_juegos_mundos m),'[]'::jsonb);
end;$function$;

create or replace function public.sala_juegos_admin_mundo_guardar(
 p_admin text,p_id uuid,p_nombre text,p_marca text,p_descripcion text,p_orden integer,
 p_portada text default '',p_fondo text default '',p_activa boolean default true
) returns uuid language plpgsql security definer set search_path to public,extensions as $function$
declare v_id uuid;
begin
 perform public._admin(p_admin);
 if length(trim(coalesce(p_nombre,'')))<2 or length(trim(p_nombre))>60 then raise exception 'El nombre del mundo debe tener entre 2 y 60 caracteres'; end if;
 if length(trim(coalesce(p_marca,'')))<2 or length(trim(p_marca))>60 then raise exception 'Indica la marca asociada'; end if;
 if p_orden is null or p_orden<1 or p_orden>100 then raise exception 'El orden debe estar entre 1 y 100'; end if;
 if length(coalesce(p_portada,''))>500000 or (coalesce(p_portada,'')<>'' and p_portada !~ '^data:image/(webp|png|jpeg);base64,') then raise exception 'Portada no válida'; end if;
 if length(coalesce(p_fondo,''))>500000 or (coalesce(p_fondo,'')<>'' and p_fondo !~ '^data:image/(webp|png|jpeg);base64,') then raise exception 'Fondo no válido'; end if;
 if p_id is null then
  insert into public.sala_juegos_mundos(nombre,marca,descripcion,orden,portada_data,fondo_data,activa)
  values(trim(p_nombre),trim(p_marca),coalesce(p_descripcion,''),p_orden,coalesce(p_portada,''),coalesce(p_fondo,''),coalesce(p_activa,true)) returning id into v_id;
 else
  update public.sala_juegos_mundos set nombre=trim(p_nombre),marca=trim(p_marca),descripcion=coalesce(p_descripcion,''),
   orden=p_orden,portada_data=coalesce(p_portada,''),fondo_data=coalesce(p_fondo,''),activa=coalesce(p_activa,true),actualizado_en=now()
  where id=p_id returning id into v_id;
  if v_id is null then raise exception 'No se encontró el mundo'; end if;
 end if;
 return v_id;
end;$function$;

create or replace function public.sala_juegos_admin_nivel_mundo_guardar(
 p_admin text,p_id uuid,p_mundo_id uuid,p_nombre text,p_orden integer,p_objetivo integer,
 p_dificultad text default 'media',p_velocidad numeric default 1,p_espacio integer default 154,p_activa boolean default true
) returns uuid language plpgsql security definer set search_path to public,extensions as $function$
declare v_id uuid;
begin
 perform public._admin(p_admin);
 if not exists(select 1 from public.sala_juegos_mundos where id=p_mundo_id) then raise exception 'Selecciona un mundo válido'; end if;
 if length(trim(coalesce(p_nombre,'')))<2 or length(trim(p_nombre))>60 then raise exception 'El nombre del nivel debe tener entre 2 y 60 caracteres'; end if;
 if p_orden is null or p_orden<1 or p_orden>100 then raise exception 'Orden de nivel no válido'; end if;
 if p_objetivo is null or p_objetivo<1 or p_objetivo>500 then raise exception 'El récord objetivo debe estar entre 1 y 500'; end if;
 if p_dificultad not in ('facil','media','dificil') then raise exception 'Dificultad no válida'; end if;
 if p_velocidad<0.7 or p_velocidad>2.5 then raise exception 'Velocidad no válida'; end if;
 if p_espacio<90 or p_espacio>220 then raise exception 'Separación de obstáculos no válida'; end if;
 if p_id is null then
  insert into public.sala_juegos_etapas(mundo_id,nombre,orden,puntaje_objetivo,dificultad,velocidad,espacio_obstaculos,activa)
  values(p_mundo_id,trim(p_nombre),p_orden,p_objetivo,p_dificultad,p_velocidad,p_espacio,coalesce(p_activa,true)) returning id into v_id;
 else
  update public.sala_juegos_etapas set mundo_id=p_mundo_id,nombre=trim(p_nombre),orden=p_orden,puntaje_objetivo=p_objetivo,
   dificultad=p_dificultad,velocidad=p_velocidad,espacio_obstaculos=p_espacio,activa=coalesce(p_activa,true),actualizado_en=now()
  where id=p_id returning id into v_id;
  if v_id is null then raise exception 'No se encontró el nivel'; end if;
 end if;
 return v_id;
end;$function$;

create or replace function public.sala_juegos_iniciar_nivel(p_ced text,p_clave text,p_nivel_id uuid)
returns uuid language plpgsql security definer set search_path to public,extensions as $function$
declare v_world uuid; v_order integer; v_id uuid;
begin
 perform public._user(p_ced,p_clave);
 select e.mundo_id,e.orden into v_world,v_order
 from public.sala_juegos_etapas e join public.sala_juegos_mundos m on m.id=e.mundo_id
 where e.id=p_nivel_id and e.activa and m.activa;
 if v_world is null then raise exception 'Este nivel no está disponible'; end if;
 if not exists(select 1 from public.sala_juegos_progreso_mundos where cedula=p_ced and mundo_id=v_world) then raise exception 'Primero debes desbloquear este mundo'; end if;
 if exists(
   select 1 from public.sala_juegos_etapas prev
   where prev.mundo_id=v_world and prev.activa and prev.orden<v_order
     and not exists(select 1 from public.sala_juegos_progreso_niveles p where p.cedula=p_ced and p.nivel_id=prev.id)
 ) and not exists(select 1 from public.sala_juegos_progreso_mundos where cedula=p_ced and mundo_id=v_world and completado_en is not null) then
   raise exception 'Completa el nivel anterior para continuar';
 end if;
 insert into public.sala_juegos_partidas(cedula,nivel_id) values(p_ced,p_nivel_id) returning id into v_id;
 return v_id;
end;$function$;

revoke all on function public.sala_juegos_mundos_usuario(text,text) from public;
revoke all on function public.sala_juegos_mundos_admin_estado(text) from public;
revoke all on function public.sala_juegos_admin_mundo_guardar(text,uuid,text,text,text,integer,text,text,boolean) from public;
revoke all on function public.sala_juegos_admin_nivel_mundo_guardar(text,uuid,uuid,text,integer,integer,text,numeric,integer,boolean) from public;
revoke all on function public.sala_juegos_iniciar_nivel(text,text,uuid) from public;
grant execute on function public.sala_juegos_mundos_usuario(text,text) to anon,authenticated;
grant execute on function public.sala_juegos_mundos_admin_estado(text) to anon,authenticated;
grant execute on function public.sala_juegos_admin_mundo_guardar(text,uuid,text,text,text,integer,text,text,boolean) to anon,authenticated;
grant execute on function public.sala_juegos_admin_nivel_mundo_guardar(text,uuid,uuid,text,integer,integer,text,numeric,integer,boolean) to anon,authenticated;
grant execute on function public.sala_juegos_iniciar_nivel(text,text,uuid) to anon,authenticated;
notify pgrst,'reload schema';
