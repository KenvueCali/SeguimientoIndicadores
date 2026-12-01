alter table public.misiones
  add column if not exists dificultad text not null default 'facil';

alter table public.misiones
  drop constraint if exists misiones_dificultad_check;

alter table public.misiones
  add constraint misiones_dificultad_check
  check (dificultad in ('facil','medio','dificil','extremo'));

create or replace function public.admin_crear_mision(
  p_admin text,
  p_titulo text,
  p_descripcion text default '',
  p_puntos integer default 0,
  p_fecha_limite timestamptz default null,
  p_fecha_inicio timestamptz default null,
  p_obligatoria boolean default false,
  p_asignacion_tipo text default 'todos',
  p_asignados_cedulas text[] default array[]::text[],
  p_insignia_nombre text default null,
  p_insignia_icono text default '🏅',
  p_dificultad text default 'facil'
)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $function$
declare
  v_id bigint;
  v_row jsonb;
  v_dificultad text := case when p_dificultad in ('facil','medio','dificil','extremo') then p_dificultad else 'facil' end;
begin
  perform public._admin(p_admin);
  if coalesce(btrim(p_titulo),'')='' then raise exception 'Falta el nombre de la misión'; end if;
  if coalesce(p_puntos,0)<=0 then raise exception 'Los puntos deben ser mayores a 0'; end if;
  if p_fecha_inicio is not null and p_fecha_limite is not null and p_fecha_limite<=p_fecha_inicio then
    raise exception 'La fecha de fin debe ser posterior a la de inicio';
  end if;

  insert into public.misiones(
    titulo,nombre,descripcion,puntos,inicio,fecha_inicio,fecha_limite,
    obligatoria,asignacion_tipo,asignados_cedulas,insignia_nombre,insignia_icono,dificultad
  )
  values(
    btrim(p_titulo),btrim(p_titulo),coalesce(p_descripcion,''),p_puntos,
    coalesce(p_fecha_inicio,now()),p_fecha_inicio,p_fecha_limite,
    coalesce(p_obligatoria,false),
    case when p_asignacion_tipo='algunos' then 'algunos' else 'todos' end,
    coalesce(p_asignados_cedulas,'{}'::text[]),
    coalesce(nullif(btrim(p_insignia_nombre),''),'Insignia: '||btrim(p_titulo)),
    coalesce(nullif(btrim(p_insignia_icono),''),'🏅'),
    v_dificultad
  )
  returning id into v_id;

  select to_jsonb(m.*) into v_row from public.misiones m where m.id=v_id;
  return v_row;
end
$function$;