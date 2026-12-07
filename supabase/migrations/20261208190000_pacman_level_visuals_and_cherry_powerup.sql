create table if not exists public.pacman_niveles_config (
  nivel smallint primary key check (nivel between 1 and 5),
  nombre text not null default '',
  fondo_data text,
  cereza_data text,
  cereza_duracion_segundos smallint not null default 7 check (cereza_duracion_segundos between 3 and 12),
  actualizado_en timestamptz not null default now()
);

create or replace function public.pacman_nivel_config_guardar(
  p_admin text,p_nivel integer,p_nombre text,p_fondo text,p_cereza text,p_duracion integer
) returns jsonb language plpgsql security definer set search_path=public,extensions
as $$
declare v jsonb;
begin
  perform public._admin(p_admin);
  if p_nivel not between 1 and 5 then raise exception 'Nivel no válido'; end if;
  if length(btrim(coalesce(p_nombre,'')))<2 or length(p_nombre)>60 then raise exception 'El nombre debe tener entre 2 y 60 caracteres'; end if;
  if p_duracion not between 3 and 12 then raise exception 'La duración debe estar entre 3 y 12 segundos'; end if;
  if p_fondo is not null and (length(p_fondo)>1800000 or p_fondo not like 'data:image/%') then raise exception 'Imagen de fondo no válida o demasiado grande'; end if;
  if p_cereza is not null and (length(p_cereza)>600000 or p_cereza not like 'data:image/%') then raise exception 'Imagen de cereza no válida o demasiado grande'; end if;
  insert into public.pacman_niveles_config(nivel,nombre,fondo_data,cereza_data,cereza_duracion_segundos,actualizado_en)
  values(p_nivel,btrim(p_nombre),p_fondo,p_cereza,p_duracion,now())
  on conflict(nivel) do update set nombre=excluded.nombre,
    fondo_data=coalesce(excluded.fondo_data,pacman_niveles_config.fondo_data),
    cereza_data=coalesce(excluded.cereza_data,pacman_niveles_config.cereza_data),
    cereza_duracion_segundos=excluded.cereza_duracion_segundos,actualizado_en=now();
  select jsonb_build_object('nivel',nivel,'nombre',nombre,'fondo',fondo_data,'cereza',cereza_data,'duracion',cereza_duracion_segundos)
  into v from public.pacman_niveles_config where nivel=p_nivel;
  return v;
end;
$$;

create or replace function public.pacman_admin_estado(p_admin text)
returns jsonb language plpgsql security definer set search_path=public,extensions
as $$
begin
  perform public._admin(p_admin);
  return jsonb_build_object(
    'images',coalesce((select jsonb_agg(imagen_data order by enemigo) from public.pacman_personajes),'[]'::jsonb),
    'levels',coalesce((select jsonb_agg(jsonb_build_object('nivel',nivel,'nombre',nombre,'fondo',fondo_data,'cereza',cereza_data,'duracion',cereza_duracion_segundos) order by nivel) from public.pacman_niveles_config),'[]'::jsonb)
  );
end;
$$;

create or replace function public.pacman_config_usuario(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path=public,extensions
as $$
begin
  perform public._user(p_ced,p_clave);
  return jsonb_build_object(
    'images',coalesce((select jsonb_agg((select p.imagen_data from public.pacman_personajes p where p.enemigo=slots.slot) order by slots.slot) from generate_series(1,4) as slots(slot)),'[]'::jsonb),
    'levels',coalesce((select jsonb_agg(jsonb_build_object('nivel',nivel,'nombre',nombre,'fondo',fondo_data,'cereza',cereza_data,'duracion',cereza_duracion_segundos) order by nivel) from public.pacman_niveles_config),'[]'::jsonb)
  );
end;
$$;

revoke all on function public.pacman_nivel_config_guardar(text,integer,text,text,text,integer) from public;
grant execute on function public.pacman_nivel_config_guardar(text,integer,text,text,text,integer) to anon,authenticated;
revoke all on function public.pacman_admin_estado(text) from public;
grant execute on function public.pacman_admin_estado(text) to anon,authenticated;
revoke all on function public.pacman_config_usuario(text,text) from public;
grant execute on function public.pacman_config_usuario(text,text) to anon,authenticated;
notify pgrst,'reload schema';