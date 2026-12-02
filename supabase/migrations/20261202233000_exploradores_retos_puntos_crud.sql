-- Puntos configurables por reto y administración CRUD sin borrar historial.
alter table public.explorador_retos add column if not exists puntos integer not null default 5;
alter table public.explorador_retos drop constraint if exists explorador_retos_puntos_check;
alter table public.explorador_retos add constraint explorador_retos_puntos_check check (puntos between 0 and 1000);
alter table public.explorador_retos_resueltos add column if not exists puntos_otorgados integer not null default 0;
update public.explorador_retos_resueltos rr set puntos_otorgados=rt.puntos
from public.explorador_retos rt where rt.id=rr.reto_id and rr.puntos_otorgados=0;

drop function if exists public.explorador_admin_guardar_reto(text,uuid,text,text,text,text,text,text);
create function public.explorador_admin_guardar_reto(
 p_admin text,p_id uuid,p_pais_codigo text,p_titulo text,p_tipo text,
 p_enunciado text,p_respuesta text,p_pista text,p_puntos integer
) returns uuid language plpgsql security definer set search_path=public,extensions as $$
declare v_id uuid;
begin
 perform public._admin(p_admin);
 if not exists(select 1 from public.explorador_paises where codigo=p_pais_codigo) then raise exception 'País no válido'; end if;
 if p_tipo not in ('acertijo','pregunta','reto') or length(trim(coalesce(p_titulo,'')))=0 or length(trim(coalesce(p_enunciado,'')))=0 or length(trim(coalesce(p_respuesta,'')))=0 then
   raise exception 'Completa el título, enunciado y respuesta correcta';
 end if;
 if p_puntos is null or p_puntos<0 or p_puntos>1000 then raise exception 'Los puntos deben estar entre 0 y 1000'; end if;
 if p_id is null then
  insert into public.explorador_retos(pais_codigo,titulo,tipo,enunciado,respuesta,pista,puntos)
  values(p_pais_codigo,trim(p_titulo),p_tipo,trim(p_enunciado),trim(p_respuesta),coalesce(p_pista,''),p_puntos) returning id into v_id;
 else
  update public.explorador_retos set pais_codigo=p_pais_codigo,titulo=trim(p_titulo),tipo=p_tipo,
   enunciado=trim(p_enunciado),respuesta=trim(p_respuesta),pista=coalesce(p_pista,''),puntos=p_puntos
  where id=p_id returning id into v_id;
  if v_id is null then raise exception 'No se encontró el reto para modificar'; end if;
 end if;
 return v_id;
end $$;

create or replace function public.explorador_admin_archivar_reto(p_admin text,p_id uuid)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_rows integer;
begin
 perform public._admin(p_admin);
 update public.explorador_retos set activo=false where id=p_id;
 get diagnostics v_rows=row_count;
 if v_rows=0 then raise exception 'No se encontró el reto'; end if;
 update public.explorador_productos set activo=false where reto_id=p_id;
 return jsonb_build_object('archivado',true,'id',p_id);
end $$;

create or replace function public.explorador_resolver_reto(p_token text,p_reto_id uuid,p_respuesta text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_reto public.explorador_retos%rowtype; v_ced text; v_resp text; v_ok text; v_points integer; v_total integer;
begin
 v_ced:=public._explorador_tester_cedula(p_token);
 if v_ced is null then raise exception 'La sesión de prueba venció. Ingresa nuevamente'; end if;
 select * into v_reto from public.explorador_retos where id=p_reto_id and activo=true;
 if not found then raise exception 'El reto no está disponible'; end if;
 if not public._explorador_pais_desbloqueado(v_ced,v_reto.pais_codigo) then raise exception 'Primero debes desbloquear este país'; end if;
 select puntos_otorgados into v_points from public.explorador_retos_resueltos where cedula=v_ced and reto_id=p_reto_id;
 if found then return jsonb_build_object('ok',true,'ya_resuelto',true,'puntos',v_points); end if;
 v_resp:=regexp_replace(translate(lower(trim(coalesce(p_respuesta,''))),'áéíóúüñ','aeiouun'),E'\\s+',' ','g');
 v_ok:=regexp_replace(translate(lower(trim(v_reto.respuesta)),'áéíóúüñ','aeiouun'),E'\\s+',' ','g');
 if v_resp<>v_ok then raise exception 'Respuesta incorrecta. Inténtalo de nuevo'; end if;
 insert into public.explorador_retos_resueltos(cedula,reto_id,respuesta_enviada,puntos_otorgados)
 values(v_ced,p_reto_id,coalesce(p_respuesta,''),v_reto.puntos) on conflict do nothing;
 select coalesce(sum(puntos_otorgados),0) into v_points from public.explorador_retos_resueltos where cedula=v_ced;
 select count(*) into v_total from public.explorador_recolecciones where cedula=v_ced;
 return jsonb_build_object('ok',true,'ya_resuelto',false,'puntos',v_reto.puntos,'puntos_totales',v_points+v_total);
end $$;

create or replace function public.explorador_resolver_reto(p_ced text,p_clave text,p_reto_id uuid,p_respuesta text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_reto public.explorador_retos%rowtype; v_ced text; v_resp text; v_ok text; v_points integer; v_total integer;
begin
 v_ced:=public._explorador_usuario_cedula(p_ced,p_clave);
 select * into v_reto from public.explorador_retos where id=p_reto_id and activo=true;
 if not found then raise exception 'El reto no está disponible'; end if;
 if not public._explorador_pais_desbloqueado(v_ced,v_reto.pais_codigo) then raise exception 'Primero debes desbloquear este país'; end if;
 select puntos_otorgados into v_points from public.explorador_retos_resueltos where cedula=v_ced and reto_id=p_reto_id;
 if found then return jsonb_build_object('ok',true,'ya_resuelto',true,'puntos',v_points); end if;
 v_resp:=regexp_replace(translate(lower(trim(coalesce(p_respuesta,''))),'áéíóúüñ','aeiouun'),E'\\s+',' ','g');
 v_ok:=regexp_replace(translate(lower(trim(v_reto.respuesta)),'áéíóúüñ','aeiouun'),E'\\s+',' ','g');
 if v_resp<>v_ok then raise exception 'Respuesta incorrecta. Inténtalo de nuevo'; end if;
 insert into public.explorador_retos_resueltos(cedula,reto_id,respuesta_enviada,puntos_otorgados)
 values(v_ced,p_reto_id,coalesce(p_respuesta,''),v_reto.puntos) on conflict do nothing;
 select coalesce(sum(puntos_otorgados),0) into v_points from public.explorador_retos_resueltos where cedula=v_ced;
 select count(*) into v_total from public.explorador_recolecciones where cedula=v_ced;
 return jsonb_build_object('ok',true,'ya_resuelto',false,'puntos',v_reto.puntos,'puntos_totales',v_points+v_total);
end $$;

create or replace function public.explorador_datos(p_token text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_ced text;
begin
 v_ced:=public._explorador_tester_cedula(p_token);
 if v_ced is null then raise exception 'La sesión de prueba venció. Ingresa nuevamente'; end if;
 return jsonb_build_object(
  'paises',coalesce((select jsonb_agg(jsonb_build_object('codigo',p.codigo,'nombre',p.nombre,'orden',p.orden,'activo',p.activo,'requisito_productos_siguiente',p.requisito_productos_siguiente,'requisito_retos_siguiente',p.requisito_retos_siguiente,'desbloqueado',public._explorador_pais_desbloqueado(v_ced,p.codigo),'productos_recolectados',(select count(*) from public.explorador_recolecciones r join public.explorador_productos pr on pr.id=r.producto_id where r.cedula=v_ced and pr.pais_codigo=p.codigo),'retos_resueltos',(select count(*) from public.explorador_retos_resueltos rr join public.explorador_retos rt on rt.id=rr.reto_id where rr.cedula=v_ced and rt.pais_codigo=p.codigo)) order by p.orden) from public.explorador_paises p where p.activo),'[]'::jsonb),
  'productos',coalesce((select jsonb_agg(jsonb_build_object('id',pr.id,'pais_codigo',pr.pais_codigo,'marca',pr.marca,'nombre',pr.nombre,'imagen_url',pr.imagen_url,'reto_id',pr.reto_id,'recolectado',exists(select 1 from public.explorador_recolecciones r where r.cedula=v_ced and r.producto_id=pr.id)) order by pr.creado_en) from public.explorador_productos pr where pr.activo),'[]'::jsonb),
  'retos',coalesce((select jsonb_agg(jsonb_build_object('id',rt.id,'pais_codigo',rt.pais_codigo,'titulo',rt.titulo,'tipo',rt.tipo,'enunciado',rt.enunciado,'pista',rt.pista,'puntos',rt.puntos,'resuelto',exists(select 1 from public.explorador_retos_resueltos rr where rr.cedula=v_ced and rr.reto_id=rt.id)) order by rt.creado_en) from public.explorador_retos rt where rt.activo),'[]'::jsonb),
  'puntos',(select count(*) from public.explorador_recolecciones where cedula=v_ced)+(select coalesce(sum(puntos_otorgados),0) from public.explorador_retos_resueltos where cedula=v_ced)
 );
end $$;

create or replace function public.explorador_datos(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_ced text;
begin
 v_ced:=public._explorador_usuario_cedula(p_ced,p_clave);
 return jsonb_build_object(
  'paises',coalesce((select jsonb_agg(jsonb_build_object('codigo',p.codigo,'nombre',p.nombre,'orden',p.orden,'activo',p.activo,'requisito_productos_siguiente',p.requisito_productos_siguiente,'requisito_retos_siguiente',p.requisito_retos_siguiente,'desbloqueado',public._explorador_pais_desbloqueado(v_ced,p.codigo),'productos_recolectados',(select count(*) from public.explorador_recolecciones r join public.explorador_productos pr on pr.id=r.producto_id where r.cedula=v_ced and pr.pais_codigo=p.codigo),'retos_resueltos',(select count(*) from public.explorador_retos_resueltos rr join public.explorador_retos rt on rt.id=rr.reto_id where rr.cedula=v_ced and rt.pais_codigo=p.codigo)) order by p.orden) from public.explorador_paises p where p.activo),'[]'::jsonb),
  'productos',coalesce((select jsonb_agg(jsonb_build_object('id',pr.id,'pais_codigo',pr.pais_codigo,'marca',pr.marca,'nombre',pr.nombre,'imagen_url',pr.imagen_url,'reto_id',pr.reto_id,'recolectado',exists(select 1 from public.explorador_recolecciones r where r.cedula=v_ced and r.producto_id=pr.id)) order by pr.creado_en) from public.explorador_productos pr where pr.activo),'[]'::jsonb),
  'retos',coalesce((select jsonb_agg(jsonb_build_object('id',rt.id,'pais_codigo',rt.pais_codigo,'titulo',rt.titulo,'tipo',rt.tipo,'enunciado',rt.enunciado,'pista',rt.pista,'puntos',rt.puntos,'resuelto',exists(select 1 from public.explorador_retos_resueltos rr where rr.cedula=v_ced and rr.reto_id=rt.id)) order by rt.creado_en) from public.explorador_retos rt where rt.activo),'[]'::jsonb),
  'puntos',(select count(*) from public.explorador_recolecciones where cedula=v_ced)+(select coalesce(sum(puntos_otorgados),0) from public.explorador_retos_resueltos where cedula=v_ced)
 );
end $$;

revoke all on function public.explorador_admin_guardar_reto(text,uuid,text,text,text,text,text,text,integer) from public,anon,authenticated;
revoke all on function public.explorador_admin_archivar_reto(text,uuid) from public,anon,authenticated;
revoke all on function public.explorador_resolver_reto(text,uuid,text) from public,anon,authenticated;
revoke all on function public.explorador_resolver_reto(text,text,uuid,text) from public,anon,authenticated;
revoke all on function public.explorador_datos(text) from public,anon,authenticated;
revoke all on function public.explorador_datos(text,text) from public,anon,authenticated;
grant execute on function public.explorador_admin_guardar_reto(text,uuid,text,text,text,text,text,text,integer) to anon,authenticated;
grant execute on function public.explorador_admin_archivar_reto(text,uuid) to anon,authenticated;
grant execute on function public.explorador_resolver_reto(text,uuid,text) to anon,authenticated;
grant execute on function public.explorador_resolver_reto(text,text,uuid,text) to anon,authenticated;
grant execute on function public.explorador_datos(text) to anon,authenticated;
grant execute on function public.explorador_datos(text,text) to anon,authenticated;
