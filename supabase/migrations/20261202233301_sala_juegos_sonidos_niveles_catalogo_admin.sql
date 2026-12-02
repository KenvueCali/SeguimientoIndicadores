-- Administrador define niveles y pájaros; los usuarios solo ven aves desbloqueadas.
create table if not exists public.sala_juegos_niveles (
  id uuid primary key default gen_random_uuid(),
  nombre text not null check (length(trim(nombre)) between 2 and 40),
  puntaje_requerido integer not null unique check (puntaje_requerido between 0 and 500),
  activa boolean not null default true,
  creado_en timestamptz not null default now()
);
alter table public.sala_juegos_aves add column if not exists puntaje_desbloqueo integer not null default 0 check (puntaje_desbloqueo between 0 and 500);
alter table public.sala_juegos_niveles enable row level security;
revoke all on public.sala_juegos_niveles from anon, authenticated;
insert into public.sala_juegos_niveles(nombre,puntaje_requerido,activa)
values ('Inicial',0,true),('Explorador',5,true),('Experto',15,true)
on conflict (puntaje_requerido) do nothing;

create or replace function public.sala_juegos_usuario(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path to public,extensions as $function$
declare v_user public.usuarios%rowtype; v_record public.sala_juegos_records%rowtype; v_points integer;
 v_month text := to_char(now() at time zone 'America/Bogota','YYYY-MM');
begin
 perform public._user(p_ced,p_clave);
 select * into v_user from public.usuarios where cedula=p_ced;
 if v_user.rol='creador' then raise exception 'El perfil creador no participa en la Sala de juegos'; end if;
 select coalesce(valor_int,2) into v_points from public.configuracion_ranking where clave='puntos_nuevo_record_flappy';
 select * into v_record from public.sala_juegos_records where cedula=p_ced;
 return jsonb_build_object(
  'points_per_record',coalesce(v_points,2),
  'record',coalesce(v_record.mejor_puntaje,0),
  'last_score',coalesce(v_record.ultimo_puntaje,0),
  'sessions',coalesce(v_record.partidas,0),
  'points_total',coalesce(v_record.puntos_acumulados,0),
  'points_month',(select coalesce(sum(puntos),0) from public.sala_juegos_recompensas where cedula=p_ced and mes=v_month),
  'levels',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',nombre,'score',puntaje_requerido,'unlocked',coalesce(v_record.mejor_puntaje,0)>=puntaje_requerido) order by puntaje_requerido) from public.sala_juegos_niveles where activa),'[]'::jsonb),
  'birds',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',nombre,'image',imagen_data,'unlock_score',puntaje_desbloqueo) order by puntaje_desbloqueo,creada_en,id)
    from public.sala_juegos_aves where activa and puntaje_desbloqueo<=coalesce(v_record.mejor_puntaje,0)),'[]'::jsonb)
 );
end;$function$;

create or replace function public.sala_juegos_admin_estado(p_admin text)
returns jsonb language plpgsql security definer set search_path to public,extensions as $function$
declare v_points integer;
begin
 perform public._admin(p_admin);
 select coalesce(valor_int,2) into v_points from public.configuracion_ranking where clave='puntos_nuevo_record_flappy';
 return jsonb_build_object(
  'points_per_record',coalesce(v_points,2),
  'levels',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',nombre,'score',puntaje_requerido,'active',activa) order by puntaje_requerido) from public.sala_juegos_niveles),'[]'::jsonb),
  'birds',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',nombre,'image',imagen_data,'active',activa,'unlock_score',puntaje_desbloqueo) order by creada_en desc) from public.sala_juegos_aves),'[]'::jsonb),
  'records',coalesce((select jsonb_agg(jsonb_build_object('cedula',r.cedula,'nombre',u.nombre,'record',r.mejor_puntaje,'points',r.puntos_acumulados,'sessions',r.partidas) order by r.mejor_puntaje desc) from public.sala_juegos_records r join public.usuarios u using(cedula)),'[]'::jsonb)
 );
end;$function$;

create or replace function public.sala_juegos_admin_nivel_guardar(p_admin text,p_id uuid,p_nombre text,p_puntaje integer,p_activa boolean default true)
returns uuid language plpgsql security definer set search_path to public,extensions as $function$
declare v_id uuid;
begin
 perform public._admin(p_admin);
 if length(trim(coalesce(p_nombre,'')))<2 or length(trim(p_nombre))>40 then raise exception 'El nombre debe tener entre 2 y 40 caracteres'; end if;
 if p_puntaje is null or p_puntaje<0 or p_puntaje>500 then raise exception 'El puntaje requerido debe estar entre 0 y 500'; end if;
 if p_id is null then
  insert into public.sala_juegos_niveles(nombre,puntaje_requerido,activa) values(trim(p_nombre),p_puntaje,coalesce(p_activa,true)) returning id into v_id;
 else
  update public.sala_juegos_niveles set nombre=trim(p_nombre),puntaje_requerido=p_puntaje,activa=coalesce(p_activa,true) where id=p_id returning id into v_id;
  if v_id is null then raise exception 'No se encontró el nivel'; end if;
 end if;
 return v_id;
end;$function$;

create or replace function public.sala_juegos_admin_nivel_eliminar(p_admin text,p_id uuid)
returns void language plpgsql security definer set search_path to public,extensions as $function$
declare v_score integer;
begin
 perform public._admin(p_admin);
 select puntaje_requerido into v_score from public.sala_juegos_niveles where id=p_id;
 if v_score is null then raise exception 'No se encontró el nivel'; end if;
 if v_score=0 then raise exception 'El nivel inicial no se puede eliminar'; end if;
 if exists(select 1 from public.sala_juegos_aves where puntaje_desbloqueo=v_score) then raise exception 'Primero reasigna las imágenes asociadas a este nivel'; end if;
 delete from public.sala_juegos_niveles where id=p_id;
end;$function$;

create or replace function public.sala_juegos_admin_ave_guardar(p_admin text,p_id uuid,p_nombre text,p_imagen text,p_activa boolean default true,p_unlock_score integer default 0)
returns uuid language plpgsql security definer set search_path to public,extensions as $function$
declare v_id uuid;
begin
 perform public._admin(p_admin);
 if length(trim(coalesce(p_nombre,'')))<2 or length(trim(p_nombre))>40 then raise exception 'El nombre debe tener entre 2 y 40 caracteres'; end if;
 if p_imagen is null or length(p_imagen)>500000 or p_imagen !~ '^data:image/(webp|png|jpeg);base64,' then raise exception 'Imagen no válida. Usa JPG, PNG o WebP de máximo 350 KB.'; end if;
 if p_unlock_score is null or not exists(select 1 from public.sala_juegos_niveles where puntaje_requerido=p_unlock_score and activa) then raise exception 'Selecciona un nivel activo válido'; end if;
 if p_id is null then
  insert into public.sala_juegos_aves(nombre,imagen_data,activa,puntaje_desbloqueo) values(trim(p_nombre),p_imagen,coalesce(p_activa,true),p_unlock_score) returning id into v_id;
 else
  update public.sala_juegos_aves set nombre=trim(p_nombre),imagen_data=p_imagen,activa=coalesce(p_activa,true),puntaje_desbloqueo=p_unlock_score,actualizada_en=now() where id=p_id returning id into v_id;
  if v_id is null then raise exception 'No se encontró el ave seleccionada'; end if;
 end if;
 return v_id;
end;$function$;

revoke all on function public.sala_juegos_admin_nivel_guardar(text,uuid,text,integer,boolean) from public;
revoke all on function public.sala_juegos_admin_nivel_eliminar(text,uuid) from public;
grant execute on function public.sala_juegos_admin_nivel_guardar(text,uuid,text,integer,boolean) to anon,authenticated;
grant execute on function public.sala_juegos_admin_nivel_eliminar(text,uuid) to anon,authenticated;
revoke all on function public.sala_juegos_usuario(text,text) from public;
revoke all on function public.sala_juegos_admin_estado(text) from public;
revoke all on function public.sala_juegos_admin_ave_guardar(text,uuid,text,text,boolean,integer) from public;
grant execute on function public.sala_juegos_usuario(text,text) to anon,authenticated;
grant execute on function public.sala_juegos_admin_estado(text) to anon,authenticated;
grant execute on function public.sala_juegos_admin_ave_guardar(text,uuid,text,text,boolean,integer) to anon,authenticated;
notify pgrst,'reload schema';
