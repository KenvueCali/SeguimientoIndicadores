-- Permite que el creador defina la ventana de validación para toda la sala STOP.
alter table public.stop_salas
  add column if not exists tiempo_validacion_segundos integer not null default 60;

alter table public.stop_salas
  drop constraint if exists stop_salas_tiempo_validacion_segundos_check;
alter table public.stop_salas
  add constraint stop_salas_tiempo_validacion_segundos_check
  check (tiempo_validacion_segundos between 15 and 600);

drop function if exists public.stop_configurar_sesion(text,text,uuid,integer,integer);
create or replace function public.stop_configurar_sesion(
  p_ced text,
  p_clave text,
  p_sala uuid,
  p_tiempo_segundos integer,
  p_rondas integer,
  p_validacion_segundos integer
) returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare s public.stop_salas%rowtype;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.stop_salas where id=p_sala for update;
  if s.id is null or s.creador_cedula<>p_ced or s.estado<>'lobby' then
    raise exception 'Solo el creador puede configurar una sala antes de iniciar';
  end if;
  if p_tiempo_segundos is null or p_tiempo_segundos<15 or p_tiempo_segundos>600 then
    raise exception 'El tiempo debe estar entre 15 segundos y 10 minutos';
  end if;
  if p_rondas is null or p_rondas<1 or p_rondas>20 then
    raise exception 'La sesión debe tener entre 1 y 20 rondas';
  end if;
  if p_validacion_segundos is null or p_validacion_segundos<15 or p_validacion_segundos>600 then
    raise exception 'El tiempo de validación debe estar entre 15 segundos y 10 minutos';
  end if;
  update public.stop_salas
  set tiempo_limite_segundos=p_tiempo_segundos,
      rondas_totales=p_rondas,
      tiempo_validacion_segundos=p_validacion_segundos
  where id=p_sala;
  return jsonb_build_object(
    'tiempo_segundos',p_tiempo_segundos,
    'rondas',p_rondas,
    'validacion_segundos',p_validacion_segundos
  );
end;
$function$;
revoke all on function public.stop_configurar_sesion(text,text,uuid,integer,integer,integer) from public;
grant execute on function public.stop_configurar_sesion(text,text,uuid,integer,integer,integer) to anon, authenticated;

-- El reloj y el vencimiento automático consultan el mismo valor guardado en la sala.
do $migration$
declare def text;
begin
  select pg_get_functiondef('public.stop_estado(text,text,uuid)'::regprocedure) into def;
  def:=replace(def,
    $old$s.stop_en + interval '60 seconds' <= now()$old$,
    $new$s.stop_en + make_interval(secs=>s.tiempo_validacion_segundos) <= now()$new$);
  def:=replace(def,
    $old$'validation_limit',60$old$,
    $new$'validation_limit',s.tiempo_validacion_segundos$new$);
  execute def;

  select pg_get_functiondef('public.stop_revision_timeout(text,text,uuid)'::regprocedure) into def;
  def:=replace(def,
    $old$s.stop_en + interval '60 seconds'$old$,
    $new$s.stop_en + make_interval(secs=>s.tiempo_validacion_segundos)$new$);
  def:=replace(def,
    $old$CASE WHEN s.stop_en IS NULL THEN 60 ELSE$old$,
    $new$CASE WHEN s.stop_en IS NULL THEN s.tiempo_validacion_segundos ELSE$new$);
  execute def;
end;
$migration$;
