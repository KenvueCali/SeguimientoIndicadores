-- Recompensa de Pac-Man por cada subnivel completado en cada partida.
create table if not exists public.pacman_recompensas_partidas (
  id bigserial primary key,
  cedula text not null references public.usuarios(cedula) on delete cascade,
  sesion_id text not null,
  subnivel smallint not null check (subnivel between 1 and 15),
  puntaje_alcanzado integer not null default 0 check (puntaje_alcanzado >= 0),
  puntos_otorgados integer not null default 10 check (puntos_otorgados = 10),
  creada_en timestamptz not null default now(),
  constraint pacman_recompensa_partida_unica unique (cedula, sesion_id, subnivel)
);
alter table public.pacman_recompensas_partidas enable row level security;
revoke all on public.pacman_recompensas_partidas from public, anon, authenticated;

drop function if exists public.pacman_subnivel_recompensa_reclamar(text,text,text,integer,integer);
-- Recompensa de Pac-Man por completar cada nivel principal (3 subniveles).
create or replace function public.pacman_nivel_recompensa_reclamar(
  p_ced text,
  p_clave text,
  p_sesion text,
  p_nivel integer,
  p_puntaje integer
) returns jsonb
language plpgsql
security definer
set search_path to public, extensions
as $function$
declare
  v_inserted bigint;
begin
  perform public._user(p_ced, p_clave);
  if exists(select 1 from public.usuarios where cedula = p_ced and rol = 'creador') then
    raise exception 'El perfil creador no participa en la Sala de juegos';
  end if;
  if p_sesion is null or length(btrim(p_sesion)) < 8 or length(btrim(p_sesion)) > 100 then
    raise exception 'Identificador de partida no válido';
  end if;
  if p_nivel is null or p_nivel < 1 or p_nivel > 5 then
    raise exception 'Nivel de Pac-Man no válido';
  end if;
  if p_puntaje is null or p_puntaje < 0 or p_puntaje > 10000000 then
    raise exception 'Puntaje de Pac-Man no válido';
  end if;

  insert into public.pacman_recompensas_partidas
    (cedula, sesion_id, subnivel, puntaje_alcanzado, puntos_otorgados)
  values (p_ced, btrim(p_sesion), p_nivel * 3, p_puntaje, 10)
  on conflict (cedula, sesion_id, subnivel) do nothing
  returning id into v_inserted;

  if v_inserted is null then
    return jsonb_build_object('awarded', false, 'already_awarded', true, 'points', 10);
  end if;

  insert into public.ajustes_puntos_admin
    (cedula, categoria, puntos, motivo, mes, creado_por)
  values (
    p_ced,
    'sala_juegos',
    10,
    'Pac-Man: nivel ' || p_nivel || ' completado (3 subniveles)',
    to_char(now() at time zone 'America/Bogota', 'YYYY-MM'),
    'Pac-Man'
  );

  return jsonb_build_object('awarded', true, 'points', 10, 'nivel', p_nivel, 'registro', v_inserted);
end;
$function$;

revoke all on function public.pacman_nivel_recompensa_reclamar(text,text,text,integer,integer) from public;
grant execute on function public.pacman_nivel_recompensa_reclamar(text,text,text,integer,integer) to anon, authenticated;
notify pgrst, 'reload schema';
