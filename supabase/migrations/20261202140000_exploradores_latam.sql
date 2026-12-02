
-- Acceso controlado: un único usuario piloto hasta la aprobación de publicación.
create table if not exists public.explorador_test_config (
  id boolean primary key default true check (id=true),
  cedula_test text references public.usuarios(cedula) on delete set null,
  actualizado_en timestamptz not null default now()
);
insert into public.explorador_test_config(id,cedula_test) values(true,null) on conflict(id) do nothing;
revoke all on public.explorador_test_config from public, anon, authenticated;

create or replace function public._explorador_es_test(p_ced text)
returns boolean language sql stable security definer set search_path=public,extensions as $$
  select exists(select 1 from public.explorador_test_config where id=true and cedula_test=p_ced)
$$;

create or replace function public.explorador_test_acceso(p_ced text,p_clave text)
returns boolean language plpgsql security definer set search_path=public,extensions as $$
begin
  perform public._user(p_ced,p_clave);
  return public._explorador_es_test(p_ced);
end $$;

create or replace function public.explorador_admin_test_config(p_admin text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
begin
  perform public._admin(p_admin);
  return (select jsonb_build_object('cedula_test',c.cedula_test,'actualizado_en',c.actualizado_en,
    'nombre_test',(select u.nombre from public.usuarios u where u.cedula=c.cedula_test))
    from public.explorador_test_config c where c.id=true);
end $$;

create or replace function public.explorador_admin_asignar_test(p_admin text,p_ced text)
returns void language plpgsql security definer set search_path=public,extensions as $$
begin
  perform public._admin(p_admin);
  if p_ced is not null and not exists(select 1 from public.usuarios where cedula=trim(p_ced)) then
    raise exception 'No existe un usuario con esa cédula';
  end if;
  update public.explorador_test_config set cedula_test=nullif(trim(coalesce(p_ced,'')),''),actualizado_en=now() where id=true;
end $$;

-- Exploradores LATAM: schema and RPCs for the 2D exploration game.
-- This migration is intentionally stored in the feature branch only; it has NOT been applied to Supabase.

create table if not exists public.explorador_paises (
  codigo text primary key,
  nombre text not null,
  orden integer not null unique,
  activo boolean not null default true,
  requisito_productos_siguiente integer not null default 3 check (requisito_productos_siguiente >= 0),
  requisito_retos_siguiente integer not null default 2 check (requisito_retos_siguiente >= 0),
  creado_en timestamptz not null default now()
);

create table if not exists public.explorador_retos (
  id uuid primary key default gen_random_uuid(),
  pais_codigo text not null references public.explorador_paises(codigo) on delete cascade,
  titulo text not null,
  tipo text not null default 'acertijo' check (tipo in ('acertijo','pregunta','reto')),
  enunciado text not null,
  respuesta text not null,
  pista text not null default '',
  activo boolean not null default true,
  creado_en timestamptz not null default now()
);

create table if not exists public.explorador_productos (
  id uuid primary key default gen_random_uuid(),
  pais_codigo text not null references public.explorador_paises(codigo) on delete cascade,
  marca text not null check (marca in ('Listerine','Lubriderm','Neutrogena')),
  nombre text not null,
  imagen_url text not null default '',
  reto_id uuid not null references public.explorador_retos(id) on delete restrict,
  activo boolean not null default true,
  creado_en timestamptz not null default now()
);

create table if not exists public.explorador_retos_resueltos (
  cedula text not null references public.usuarios(cedula) on delete cascade,
  reto_id uuid not null references public.explorador_retos(id) on delete cascade,
  respuesta_enviada text not null default '',
  resuelto_en timestamptz not null default now(),
  primary key (cedula, reto_id)
);

create table if not exists public.explorador_recolecciones (
  cedula text not null references public.usuarios(cedula) on delete cascade,
  producto_id uuid not null references public.explorador_productos(id) on delete cascade,
  recolectado_en timestamptz not null default now(),
  primary key (cedula, producto_id)
);

create index if not exists explorador_retos_pais_idx on public.explorador_retos(pais_codigo, activo);
create index if not exists explorador_productos_pais_idx on public.explorador_productos(pais_codigo, activo);
create index if not exists explorador_recolecciones_cedula_idx on public.explorador_recolecciones(cedula);
create index if not exists explorador_retos_resueltos_cedula_idx on public.explorador_retos_resueltos(cedula);

insert into public.explorador_paises(codigo,nombre,orden,requisito_productos_siguiente,requisito_retos_siguiente) values
('CO','Colombia',1,3,2),('MX','México',2,3,2),('BR','Brasil',3,3,2),('AR','Argentina',4,3,2),
('CL','Chile',5,3,2),('PE','Perú',6,3,2),('EC','Ecuador',7,3,2),('VE','Venezuela',8,3,2),
('BO','Bolivia',9,3,2),('PY','Paraguay',10,3,2),('UY','Uruguay',11,3,2),('PA','Panamá',12,3,2),
('CR','Costa Rica',13,3,2),('NI','Nicaragua',14,3,2),('HN','Honduras',15,3,2),('SV','El Salvador',16,3,2),
('GT','Guatemala',17,3,2),('CU','Cuba',18,3,2),('DO','República Dominicana',19,3,2),('HT','Haití',20,3,2)
on conflict (codigo) do nothing;

alter table public.explorador_paises enable row level security;
alter table public.explorador_retos enable row level security;
alter table public.explorador_productos enable row level security;
alter table public.explorador_retos_resueltos enable row level security;
alter table public.explorador_recolecciones enable row level security;
revoke all on public.explorador_paises, public.explorador_retos, public.explorador_productos,
  public.explorador_retos_resueltos, public.explorador_recolecciones from anon, authenticated;

create or replace function public._explorador_pais_desbloqueado(p_ced text, p_codigo text)
returns boolean language plpgsql security definer set search_path=public,extensions as $$
declare v_orden integer; v_prev public.explorador_paises%rowtype; v_productos integer; v_retos integer;
begin
  select orden into v_orden from public.explorador_paises where codigo=p_codigo and activo=true;
  if v_orden is null then return false; end if;
  select * into v_prev from public.explorador_paises where activo=true and orden < v_orden order by orden desc limit 1;
  if not found then return true; end if;
  select count(*) into v_productos from public.explorador_recolecciones r
    join public.explorador_productos pr on pr.id=r.producto_id
    where r.cedula=p_ced and pr.pais_codigo=v_prev.codigo;
  select count(*) into v_retos from public.explorador_retos_resueltos rr
    join public.explorador_retos rt on rt.id=rr.reto_id
    where rr.cedula=p_ced and rt.pais_codigo=v_prev.codigo;
  return v_productos >= v_prev.requisito_productos_siguiente
     and v_retos >= v_prev.requisito_retos_siguiente;
end $$;

create or replace function public.explorador_datos(p_ced text, p_clave text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_result jsonb;
begin
  perform public._user(p_ced,p_clave);
  if not public._explorador_es_test(p_ced) then raise exception 'Exploradores LATAM está habilitado únicamente para el usuario de pruebas'; end if;
  select jsonb_build_object(
    'paises', coalesce((select jsonb_agg(jsonb_build_object(
      'codigo',p.codigo,'nombre',p.nombre,'orden',p.orden,'activo',p.activo,
      'requisito_productos_siguiente',p.requisito_productos_siguiente,
      'requisito_retos_siguiente',p.requisito_retos_siguiente,
      'desbloqueado',public._explorador_pais_desbloqueado(p_ced,p.codigo),
      'productos_recolectados',(select count(*) from public.explorador_recolecciones r join public.explorador_productos pr on pr.id=r.producto_id where r.cedula=p_ced and pr.pais_codigo=p.codigo),
      'retos_resueltos',(select count(*) from public.explorador_retos_resueltos rr join public.explorador_retos rt on rt.id=rr.reto_id where rr.cedula=p_ced and rt.pais_codigo=p.codigo)
    ) order by p.orden) from public.explorador_paises p where p.activo), '[]'::jsonb),
    'productos', coalesce((select jsonb_agg(jsonb_build_object('id',pr.id,'pais_codigo',pr.pais_codigo,'marca',pr.marca,'nombre',pr.nombre,'imagen_url',pr.imagen_url,'reto_id',pr.reto_id,'recolectado',exists(select 1 from public.explorador_recolecciones r where r.cedula=p_ced and r.producto_id=pr.id)) order by pr.creado_en) from public.explorador_productos pr where pr.activo), '[]'::jsonb),
    'retos', coalesce((select jsonb_agg(jsonb_build_object('id',rt.id,'pais_codigo',rt.pais_codigo,'titulo',rt.titulo,'tipo',rt.tipo,'enunciado',rt.enunciado,'pista',rt.pista,'resuelto',exists(select 1 from public.explorador_retos_resueltos rr where rr.cedula=p_ced and rr.reto_id=rt.id)) order by rt.creado_en) from public.explorador_retos rt where rt.activo), '[]'::jsonb),
    'puntos', (select count(*) from public.explorador_recolecciones where cedula=p_ced)
  ) into v_result;
  return v_result;
end $$;

create or replace function public.explorador_resolver_reto(p_ced text,p_clave text,p_reto_id uuid,p_respuesta text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_reto public.explorador_retos%rowtype; v_ok boolean; v_respuesta text; v_correcta text;
begin
  perform public._user(p_ced,p_clave);
  if not public._explorador_es_test(p_ced) then raise exception 'No tienes acceso a la prueba de Exploradores LATAM'; end if;
  select * into v_reto from public.explorador_retos where id=p_reto_id and activo=true;
  if not found then raise exception 'El reto no está disponible'; end if;
  if not public._explorador_pais_desbloqueado(p_ced,v_reto.pais_codigo) then raise exception 'Primero debes desbloquear este país'; end if;
  if exists(select 1 from public.explorador_retos_resueltos where cedula=p_ced and reto_id=p_reto_id) then
    return jsonb_build_object('ok',true,'ya_resuelto',true);
  end if;
  v_respuesta := regexp_replace(lower(trim(coalesce(p_respuesta,''))), E'\\s+', ' ', 'g');
  v_correcta := regexp_replace(lower(trim(v_reto.respuesta)), E'\\s+', ' ', 'g');
  v_ok := v_respuesta = v_correcta;
  if not v_ok then raise exception 'Respuesta incorrecta. Inténtalo de nuevo'; end if;
  insert into public.explorador_retos_resueltos(cedula,reto_id,respuesta_enviada) values(p_ced,p_reto_id,coalesce(p_respuesta,''))
  on conflict do nothing;
  return jsonb_build_object('ok',true,'ya_resuelto',false);
end $$;

create or replace function public.explorador_recolectar(p_ced text,p_clave text,p_producto_id uuid)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_producto public.explorador_productos%rowtype; v_nueva boolean; v_rows integer;
begin
  perform public._user(p_ced,p_clave);
  if not public._explorador_es_test(p_ced) then raise exception 'No tienes acceso a la prueba de Exploradores LATAM'; end if;
  select * into v_producto from public.explorador_productos where id=p_producto_id and activo=true;
  if not found then raise exception 'Producto no disponible'; end if;
  if not public._explorador_pais_desbloqueado(p_ced,v_producto.pais_codigo) then raise exception 'Primero debes desbloquear este país'; end if;
  if v_producto.reto_id is not null and not exists(select 1 from public.explorador_retos_resueltos where cedula=p_ced and reto_id=v_producto.reto_id) then
    raise exception 'Debes superar el reto asociado antes de recolectar este producto';
  end if;
  insert into public.explorador_recolecciones(cedula,producto_id) values(p_ced,p_producto_id) on conflict do nothing;
  get diagnostics v_rows = row_count;
  v_nueva := v_rows > 0;
  return jsonb_build_object('ok',true,'nueva',v_nueva,'puntos',1);
end $$;

create or replace function public.explorador_admin_datos(p_admin text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
begin
  perform public._admin(p_admin);
  return jsonb_build_object(
    'paises',coalesce((select jsonb_agg(to_jsonb(p) order by p.orden) from public.explorador_paises p),'[]'::jsonb),
    'productos',coalesce((select jsonb_agg(to_jsonb(pr) order by pr.creado_en desc) from public.explorador_productos pr),'[]'::jsonb),
    'retos',coalesce((select jsonb_agg(to_jsonb(rt) order by rt.creado_en desc) from public.explorador_retos rt),'[]'::jsonb)
  );
end $$;

create or replace function public.explorador_admin_guardar_pais(p_admin text,p_codigo text,p_nombre text,p_orden integer,p_req_productos integer,p_req_retos integer,p_activo boolean)
returns void language plpgsql security definer set search_path=public,extensions as $$
begin
  perform public._admin(p_admin);
  if p_codigo !~ '^[A-Z]{2}$' or length(trim(p_nombre))=0 or p_orden < 1 or p_req_productos < 0 or p_req_retos < 0 then raise exception 'Configuración de país no válida'; end if;
  update public.explorador_paises set nombre=trim(p_nombre),orden=p_orden,requisito_productos_siguiente=p_req_productos,requisito_retos_siguiente=p_req_retos,activo=coalesce(p_activo,true) where codigo=p_codigo;
  if not found then insert into public.explorador_paises(codigo,nombre,orden,requisito_productos_siguiente,requisito_retos_siguiente,activo) values(p_codigo,trim(p_nombre),p_orden,p_req_productos,p_req_retos,coalesce(p_activo,true)); end if;
end $$;

create or replace function public.explorador_admin_guardar_reto(p_admin text,p_id uuid,p_pais_codigo text,p_titulo text,p_tipo text,p_enunciado text,p_respuesta text,p_pista text)
returns uuid language plpgsql security definer set search_path=public,extensions as $$
declare v_id uuid;
begin
  perform public._admin(p_admin);
  if not exists(select 1 from public.explorador_paises where codigo=p_pais_codigo) then raise exception 'País no válido'; end if;
  if p_tipo not in ('acertijo','pregunta','reto') or length(trim(p_titulo))=0 or length(trim(p_enunciado))=0 or length(trim(p_respuesta))=0 then raise exception 'Completa el título, enunciado y respuesta correcta'; end if;
  if p_id is null then
    insert into public.explorador_retos(pais_codigo,titulo,tipo,enunciado,respuesta,pista) values(p_pais_codigo,trim(p_titulo),p_tipo,trim(p_enunciado),trim(p_respuesta),coalesce(p_pista,'')) returning id into v_id;
  else
    update public.explorador_retos set pais_codigo=p_pais_codigo,titulo=trim(p_titulo),tipo=p_tipo,enunciado=trim(p_enunciado),respuesta=trim(p_respuesta),pista=coalesce(p_pista,'') where id=p_id returning id into v_id;
  end if;
  return v_id;
end $$;

create or replace function public.explorador_admin_guardar_producto(p_admin text,p_id uuid,p_pais_codigo text,p_marca text,p_nombre text,p_imagen_url text,p_reto_id uuid)
returns uuid language plpgsql security definer set search_path=public,extensions as $$
declare v_id uuid;
begin
  perform public._admin(p_admin);
  if not exists(select 1 from public.explorador_paises where codigo=p_pais_codigo) then raise exception 'País no válido'; end if;
  if p_marca not in ('Listerine','Lubriderm','Neutrogena') or length(trim(p_nombre))=0 then raise exception 'Marca o nombre de producto no válido'; end if;
  if p_reto_id is null then raise exception 'Cada producto debe tener un reto asociado'; end if;
  if coalesce(p_imagen_url,'') <> '' and p_imagen_url !~ '^https?://' then raise exception 'La imagen debe usar una URL http o https'; end if;
  if p_reto_id is not null and not exists(select 1 from public.explorador_retos where id=p_reto_id and pais_codigo=p_pais_codigo) then raise exception 'El reto debe pertenecer al mismo país'; end if;
  if p_id is null then
    insert into public.explorador_productos(pais_codigo,marca,nombre,imagen_url,reto_id) values(p_pais_codigo,p_marca,trim(p_nombre),coalesce(p_imagen_url,''),p_reto_id) returning id into v_id;
  else
    update public.explorador_productos set pais_codigo=p_pais_codigo,marca=p_marca,nombre=trim(p_nombre),imagen_url=coalesce(p_imagen_url,''),reto_id=p_reto_id where id=p_id returning id into v_id;
  end if;
  return v_id;
end $$;

revoke all on function public._explorador_pais_desbloqueado(text,text) from public, anon, authenticated;

revoke all on function public._explorador_es_test(text) from public, anon, authenticated;
revoke all on function public.explorador_test_acceso(text,text) from public;
revoke all on function public.explorador_admin_test_config(text) from public;
revoke all on function public.explorador_admin_asignar_test(text,text) from public;
grant execute on function public.explorador_test_acceso(text,text) to anon, authenticated;
grant execute on function public.explorador_admin_test_config(text) to anon, authenticated;
grant execute on function public.explorador_admin_asignar_test(text,text) to anon, authenticated;

revoke all on function public.explorador_datos(text,text) from public;
revoke all on function public.explorador_resolver_reto(text,text,uuid,text) from public;
revoke all on function public.explorador_recolectar(text,text,uuid) from public;
revoke all on function public.explorador_admin_datos(text) from public;
revoke all on function public.explorador_admin_guardar_pais(text,text,text,integer,integer,integer,boolean) from public;
revoke all on function public.explorador_admin_guardar_reto(text,uuid,text,text,text,text,text,text) from public;
revoke all on function public.explorador_admin_guardar_producto(text,uuid,text,text,text,text,uuid) from public;

grant execute on function public.explorador_datos(text,text) to anon, authenticated;
grant execute on function public.explorador_resolver_reto(text,text,uuid,text) to anon, authenticated;
grant execute on function public.explorador_recolectar(text,text,uuid) to anon, authenticated;
grant execute on function public.explorador_admin_datos(text) to anon, authenticated;
grant execute on function public.explorador_admin_guardar_pais(text,text,text,integer,integer,integer,boolean) to anon, authenticated;
grant execute on function public.explorador_admin_guardar_reto(text,uuid,text,text,text,text,text,text) to anon, authenticated;
grant execute on function public.explorador_admin_guardar_producto(text,uuid,text,text,text,text,uuid) to anon, authenticated;
