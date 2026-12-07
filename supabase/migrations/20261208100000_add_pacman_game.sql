-- Pac-Man para Sala de juegos: imágenes personalizadas de enemigos.
create table if not exists public.pacman_personajes (
  enemigo smallint primary key check (enemigo between 1 and 4),
  imagen_data text not null,
  actualizado_en timestamptz not null default now(),
  constraint pacman_personajes_imagen_size check (length(imagen_data) <= 500000),
  constraint pacman_personajes_imagen_type check (imagen_data ~ '^data:image/(webp|png|jpeg);base64,')
);
alter table public.pacman_personajes enable row level security;
revoke all on public.pacman_personajes from anon, authenticated;

create or replace function public.pacman_config_usuario(p_ced text,p_clave text)
returns jsonb
language plpgsql security definer set search_path to public,extensions
as $function$
begin
  perform public._user(p_ced,p_clave);
  if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then
    raise exception 'El perfil creador no participa en la Sala de juegos';
  end if;
  return jsonb_build_object(
    'images',coalesce((select jsonb_agg((select p.imagen_data from public.pacman_personajes p where p.enemigo=slots.slot) order by slots.slot) from generate_series(1,4) as slots(slot)),'[]'::jsonb)
  );
end;
$function$;

create or replace function public.pacman_admin_estado(p_admin text)
returns jsonb
language plpgsql security definer set search_path to public,extensions
as $function$
begin
  perform public._admin(p_admin);
  return jsonb_build_object(
    'images',coalesce((select jsonb_agg(imagen_data order by enemigo) from public.pacman_personajes),'[]'::jsonb)
  );
end;
$function$;

create or replace function public.pacman_admin_imagen_guardar(p_admin text,p_enemigo integer,p_imagen text)
returns void
language plpgsql security definer set search_path to public,extensions
as $function$
begin
  perform public._admin(p_admin);
  if p_enemigo is null or p_enemigo<1 or p_enemigo>4 then
    raise exception 'Selecciona uno de los cuatro enemigos';
  end if;
  if p_imagen is null or length(p_imagen)>500000 or p_imagen !~ '^data:image/(webp|png|jpeg);base64,' then
    raise exception 'Imagen no válida. Usa JPG, PNG o WebP optimizado de máximo 350 KB.';
  end if;
  insert into public.pacman_personajes(enemigo,imagen_data,actualizado_en)
  values(p_enemigo,p_imagen,now())
  on conflict(enemigo) do update set imagen_data=excluded.imagen_data,actualizado_en=now();
end;
$function$;

revoke all on function public.pacman_config_usuario(text,text) from public;
revoke all on function public.pacman_admin_estado(text) from public;
revoke all on function public.pacman_admin_imagen_guardar(text,integer,text) from public;
grant execute on function public.pacman_config_usuario(text,text) to anon,authenticated;
grant execute on function public.pacman_admin_estado(text) to anon,authenticated;
grant execute on function public.pacman_admin_imagen_guardar(text,integer,text) to anon,authenticated;
notify pgrst,'reload schema';
