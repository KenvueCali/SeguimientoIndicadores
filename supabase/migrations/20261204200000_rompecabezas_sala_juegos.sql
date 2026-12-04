
create table if not exists public.rompecabezas_niveles (
 id uuid primary key default gen_random_uuid(),
 nombre text not null check (length(btrim(nombre)) between 2 and 70),
 orden integer not null default 1 check (orden > 0),
 piezas integer not null default 9 check (piezas in (4,9,16,25,36,49,64,81,100)),
 puntos integer not null default 5 check (puntos between 0 and 1000),
 activa boolean not null default true,
 creado_en timestamptz not null default now(),
 actualizado_en timestamptz not null default now()
);
create table if not exists public.rompecabezas_imagenes (
 id uuid primary key default gen_random_uuid(),
 nivel_id uuid not null references public.rompecabezas_niveles(id) on delete cascade,
 nombre text not null check (length(btrim(nombre)) between 1 and 120),
 imagen_data text not null,
 vista_previa_data text not null,
 activa boolean not null default true,
 creada_en timestamptz not null default now()
);
create index if not exists rompecabezas_imagenes_nivel_activa_idx on public.rompecabezas_imagenes(nivel_id,activa);
create table if not exists public.rompecabezas_intentos (
 id uuid primary key default gen_random_uuid(),
 cedula text not null references public.usuarios(cedula) on delete cascade,
 nivel_id uuid not null references public.rompecabezas_niveles(id) on delete cascade,
 imagen_id uuid references public.rompecabezas_imagenes(id) on delete set null,
 piezas integer not null,
 puntos_configurados integer not null,
 iniciada_en timestamptz not null default now(),
 finalizada_en timestamptz,
 puntos_otorgados integer not null default 0
);
create index if not exists rompecabezas_intentos_usuario_idx on public.rompecabezas_intentos(cedula,iniciada_en desc);
create table if not exists public.rompecabezas_completados (
 cedula text not null references public.usuarios(cedula) on delete cascade,
 nivel_id uuid not null references public.rompecabezas_niveles(id) on delete cascade,
 imagen_id uuid references public.rompecabezas_imagenes(id) on delete set null,
 intento_id uuid not null unique references public.rompecabezas_intentos(id) on delete cascade,
 puntos integer not null default 0 check (puntos >= 0),
 completado_en timestamptz not null default now(),
 primary key(cedula,nivel_id)
);
alter table public.rompecabezas_niveles enable row level security;
alter table public.rompecabezas_imagenes enable row level security;
alter table public.rompecabezas_intentos enable row level security;
alter table public.rompecabezas_completados enable row level security;
revoke all on public.rompecabezas_niveles,public.rompecabezas_imagenes,public.rompecabezas_intentos,public.rompecabezas_completados from anon,authenticated;

create or replace function public.rompecabezas_admin_estado(p_admin text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
begin
 perform public._admin(p_admin);
 return coalesce((select jsonb_agg(
   jsonb_build_object('id',n.id,'name',n.nombre,'order',n.orden,'pieces',n.piezas,'points',n.puntos,'active',n.activa,
    'images',coalesce((select jsonb_agg(jsonb_build_object('id',i.id,'name',i.nombre,'preview',i.vista_previa_data,'active',i.activa) order by i.creada_en desc)
      from public.rompecabezas_imagenes i where i.nivel_id=n.id),'[]'::jsonb))
   order by n.orden,n.creado_en) from public.rompecabezas_niveles n),'[]'::jsonb);
end; $$;

create or replace function public.rompecabezas_admin_nivel_guardar(
 p_admin text,p_id uuid,p_nombre text,p_orden integer,p_piezas integer,p_puntos integer,p_activa boolean default true
) returns uuid language plpgsql security definer set search_path=public,extensions as $$
declare v_id uuid;
begin
 perform public._admin(p_admin);
 if length(btrim(coalesce(p_nombre,'')))<2 or length(btrim(p_nombre))>70 then raise exception 'El nombre debe tener entre 2 y 70 caracteres'; end if;
 if p_orden is null or p_orden<1 then raise exception 'El orden debe ser mayor que cero'; end if;
 if p_piezas not in (4,9,16,25,36,49,64,81,100) then raise exception 'Selecciona una cantidad de fichas válida'; end if;
 if p_puntos is null or p_puntos<0 or p_puntos>1000 then raise exception 'Los puntos deben estar entre 0 y 1000'; end if;
 if p_id is null then
  insert into public.rompecabezas_niveles(nombre,orden,piezas,puntos,activa) values(btrim(p_nombre),p_orden,p_piezas,p_puntos,coalesce(p_activa,true)) returning id into v_id;
 else
  update public.rompecabezas_niveles set nombre=btrim(p_nombre),orden=p_orden,piezas=p_piezas,puntos=p_puntos,activa=coalesce(p_activa,true),actualizado_en=now() where id=p_id returning id into v_id;
  if v_id is null then raise exception 'No se encontró el nivel'; end if;
 end if;
 return v_id;
end; $$;

create or replace function public.rompecabezas_admin_nivel_eliminar(p_admin text,p_id uuid)
returns void language plpgsql security definer set search_path=public,extensions as $$
begin
 perform public._admin(p_admin);
 if exists(select 1 from public.rompecabezas_completados where nivel_id=p_id) then raise exception 'Este nivel ya tiene avances de usuarios. Desactívalo para conservar el historial.'; end if;
 delete from public.rompecabezas_niveles where id=p_id;
 if not found then raise exception 'No se encontró el nivel'; end if;
end; $$;

create or replace function public.rompecabezas_admin_imagen_guardar(
 p_admin text,p_id uuid,p_nivel_id uuid,p_nombre text,p_imagen text,p_preview text,p_activa boolean default true
) returns uuid language plpgsql security definer set search_path=public,extensions as $$
declare v_id uuid;
begin
 perform public._admin(p_admin);
 if not exists(select 1 from public.rompecabezas_niveles where id=p_nivel_id) then raise exception 'Selecciona un nivel válido'; end if;
 if length(btrim(coalesce(p_nombre,'')))<1 or length(p_nombre)>120 then raise exception 'Nombre de imagen no válido'; end if;
 if p_imagen is null or length(p_imagen)>1500000 or p_imagen not like 'data:image/webp;base64,%' then raise exception 'La imagen optimizada es demasiado grande o no es WebP'; end if;
 if p_preview is null or length(p_preview)>180000 or p_preview not like 'data:image/webp;base64,%' then raise exception 'La vista previa no es válida'; end if;
 if p_id is null then
  insert into public.rompecabezas_imagenes(nivel_id,nombre,imagen_data,vista_previa_data,activa)
  values(p_nivel_id,btrim(p_nombre),p_imagen,p_preview,coalesce(p_activa,true)) returning id into v_id;
 else
  update public.rompecabezas_imagenes set nivel_id=p_nivel_id,nombre=btrim(p_nombre),imagen_data=p_imagen,vista_previa_data=p_preview,activa=coalesce(p_activa,true)
  where id=p_id returning id into v_id;
  if v_id is null then raise exception 'No se encontró la imagen'; end if;
 end if;
 return v_id;
end; $$;

create or replace function public.rompecabezas_admin_imagen_estado(p_admin text,p_id uuid,p_activa boolean)
returns void language plpgsql security definer set search_path=public,extensions as $$
begin
 perform public._admin(p_admin);
 update public.rompecabezas_imagenes set activa=coalesce(p_activa,false) where id=p_id;
 if not found then raise exception 'No se encontró la imagen'; end if;
end; $$;

create or replace function public.rompecabezas_admin_imagen_eliminar(p_admin text,p_id uuid)
returns void language plpgsql security definer set search_path=public,extensions as $$
begin
 perform public._admin(p_admin);
 delete from public.rompecabezas_imagenes where id=p_id;
 if not found then raise exception 'No se encontró la imagen'; end if;
end; $$;

create or replace function public.rompecabezas_usuario_estado(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
begin
 perform public._user(p_ced,p_clave);
 if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en la Sala de juegos'; end if;
 return jsonb_build_object(
  'levels',coalesce((select jsonb_agg(jsonb_build_object(
   'id',n.id,'name',n.nombre,'order',n.orden,'pieces',n.piezas,'points',n.puntos,
   'images_count',(select count(*) from public.rompecabezas_imagenes i where i.nivel_id=n.id and i.activa),
   'completed',exists(select 1 from public.rompecabezas_completados c where c.cedula=p_ced and c.nivel_id=n.id),
   'completed_at',(select c.completado_en from public.rompecabezas_completados c where c.cedula=p_ced and c.nivel_id=n.id)
  ) order by n.orden,n.creado_en) from public.rompecabezas_niveles n where n.activa),'[]'::jsonb),
  'completed_count',(select count(*) from public.rompecabezas_completados where cedula=p_ced),
  'points_total',(select coalesce(sum(puntos),0) from public.sala_juegos_recompensas where cedula=p_ced)
 );
end; $$;

create or replace function public.rompecabezas_iniciar(p_ced text,p_clave text,p_nivel_id uuid)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_level public.rompecabezas_niveles%rowtype; v_image public.rompecabezas_imagenes%rowtype; v_attempt uuid;
begin
 perform public._user(p_ced,p_clave);
 if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en la Sala de juegos'; end if;
 select * into v_level from public.rompecabezas_niveles where id=p_nivel_id and activa;
 if v_level.id is null then raise exception 'Este nivel no está disponible'; end if;
 select * into v_image from public.rompecabezas_imagenes where nivel_id=p_nivel_id and activa order by random() limit 1;
 if v_image.id is null then raise exception 'Este nivel todavía no tiene imágenes disponibles'; end if;
 insert into public.rompecabezas_intentos(cedula,nivel_id,imagen_id,piezas,puntos_configurados)
 values(p_ced,p_nivel_id,v_image.id,v_level.piezas,v_level.puntos) returning id into v_attempt;
 return jsonb_build_object('attempt_id',v_attempt,'level_id',v_level.id,'level_name',v_level.nombre,
  'image_id',v_image.id,'image_name',v_image.nombre,'image_data',v_image.imagen_data,
  'pieces',v_level.piezas,'points',v_level.puntos,'started_at',now());
end; $$;

create or replace function public.rompecabezas_finalizar(p_ced text,p_clave text,p_intento uuid)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_attempt public.rompecabezas_intentos%rowtype; v_reward integer:=0; v_partida uuid; v_already boolean:=false; v_elapsed integer; v_total integer;
begin
 perform public._user(p_ced,p_clave);
 if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en la Sala de juegos'; end if;
 perform pg_advisory_xact_lock(hashtext('rompecabezas:'||p_ced));
 select * into v_attempt from public.rompecabezas_intentos where id=p_intento and cedula=p_ced and finalizada_en is null for update;
 if v_attempt.id is null then raise exception 'La partida no existe o ya fue cerrada'; end if;
 v_elapsed:=extract(epoch from(clock_timestamp()-v_attempt.iniciada_en));
 if v_elapsed<greatest(8,ceil(v_attempt.piezas*0.55)::integer) then raise exception 'Sigue armando el rompecabezas antes de reclamar los puntos'; end if;
 if v_elapsed>14400 then raise exception 'La partida expiró. Inicia una nueva partida'; end if;
 v_already:=exists(select 1 from public.rompecabezas_completados where cedula=p_ced and nivel_id=v_attempt.nivel_id);
 if not v_already then
  v_reward:=v_attempt.puntos_configurados;
  insert into public.sala_juegos_partidas(cedula,iniciada_en,finalizada_en,puntaje,puntos_otorgados,nivel_id,es_repeticion)
  values(p_ced,v_attempt.iniciada_en,now(),1,v_reward,null,false) returning id into v_partida;
  if v_reward>0 then
   insert into public.sala_juegos_recompensas(cedula,partida_id,mes,puntos)
   values(p_ced,v_partida,to_char(now() at time zone 'America/Bogota','YYYY-MM'),v_reward);
  end if;
  insert into public.rompecabezas_completados(cedula,nivel_id,imagen_id,intento_id,puntos)
  values(p_ced,v_attempt.nivel_id,v_attempt.imagen_id,p_intento,v_reward);
 end if;
 update public.rompecabezas_intentos set finalizada_en=now(),puntos_otorgados=v_reward where id=p_intento;
 select coalesce(sum(puntos),0) into v_total from public.sala_juegos_recompensas where cedula=p_ced;
 return jsonb_build_object('completed',true,'already_completed',v_already,'points_earned',v_reward,'points_total',v_total,'elapsed_seconds',v_elapsed);
end; $$;

revoke all on function public.rompecabezas_admin_estado(text) from public;
revoke all on function public.rompecabezas_admin_nivel_guardar(text,uuid,text,integer,integer,integer,boolean) from public;
revoke all on function public.rompecabezas_admin_nivel_eliminar(text,uuid) from public;
revoke all on function public.rompecabezas_admin_imagen_guardar(text,uuid,uuid,text,text,text,boolean) from public;
revoke all on function public.rompecabezas_admin_imagen_estado(text,uuid,boolean) from public;
revoke all on function public.rompecabezas_admin_imagen_eliminar(text,uuid) from public;
revoke all on function public.rompecabezas_usuario_estado(text,text) from public;
revoke all on function public.rompecabezas_iniciar(text,text,uuid) from public;
revoke all on function public.rompecabezas_finalizar(text,text,uuid) from public;
grant execute on function public.rompecabezas_admin_estado(text) to anon,authenticated;
grant execute on function public.rompecabezas_admin_nivel_guardar(text,uuid,text,integer,integer,integer,boolean) to anon,authenticated;
grant execute on function public.rompecabezas_admin_nivel_eliminar(text,uuid) to anon,authenticated;
grant execute on function public.rompecabezas_admin_imagen_guardar(text,uuid,uuid,text,text,text,boolean) to anon,authenticated;
grant execute on function public.rompecabezas_admin_imagen_estado(text,uuid,boolean) to anon,authenticated;
grant execute on function public.rompecabezas_admin_imagen_eliminar(text,uuid) to anon,authenticated;
grant execute on function public.rompecabezas_usuario_estado(text,text) to anon,authenticated;
grant execute on function public.rompecabezas_iniciar(text,text,uuid) to anon,authenticated;
grant execute on function public.rompecabezas_finalizar(text,text,uuid) to anon,authenticated;
