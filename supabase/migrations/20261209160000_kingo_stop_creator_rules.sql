-- Reglas acordadas por el creador y compartidas con toda la sala STOP.
alter table public.stop_salas
  add column if not exists reglas jsonb not null default '[]'::jsonb;
alter table public.stop_salas
  drop constraint if exists stop_salas_reglas_array_check;
alter table public.stop_salas
  add constraint stop_salas_reglas_array_check
  check (jsonb_typeof(reglas)='array' and jsonb_array_length(reglas)<=12);

drop function if exists public.stop_configurar_sesion(text,text,uuid,integer,integer,integer);
create or replace function public.stop_configurar_sesion(
  p_ced text,p_clave text,p_sala uuid,p_tiempo_segundos integer,p_rondas integer,
  p_validacion_segundos integer,p_reglas jsonb default '[]'::jsonb
) returns jsonb
language plpgsql security definer set search_path to 'public','extensions'
as $function$
declare s public.stop_salas%rowtype; clean_rules jsonb;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.stop_salas where id=p_sala for update;
  if s.id is null or s.creador_cedula<>p_ced or s.estado<>'lobby' then
    raise exception 'Solo el creador puede configurar una sala antes de iniciar';
  end if;
  if p_tiempo_segundos is null or p_tiempo_segundos<15 or p_tiempo_segundos>600 then
    raise exception 'El tiempo debe estar entre 15 segundos y 10 minutos';
  end if;
  if p_rondas is null or p_rondas<1 or p_rondas>20 then raise exception 'La sesión debe tener entre 1 y 20 rondas'; end if;
  if p_validacion_segundos is null or p_validacion_segundos<15 or p_validacion_segundos>600 then
    raise exception 'El tiempo de validación debe estar entre 15 segundos y 10 minutos';
  end if;
  if p_reglas is null or jsonb_typeof(p_reglas)<>'array' or jsonb_array_length(p_reglas)>12 then raise exception 'Define hasta 12 reglas'; end if;
  if exists(select 1 from jsonb_array_elements(p_reglas) x where jsonb_typeof(x)<>'string' or length(btrim(x#>>'{}')) not between 1 and 140) then
    raise exception 'Cada regla debe tener entre 1 y 140 caracteres';
  end if;
  select coalesce(jsonb_agg(to_jsonb(rule_text) order by ord),'[]'::jsonb) into clean_rules
  from (select distinct btrim(value) as rule_text,min(ord) as ord
        from jsonb_array_elements_text(p_reglas) with ordinality as r(value,ord)
        group by btrim(value)) normalized;
  update public.stop_salas set tiempo_limite_segundos=p_tiempo_segundos,rondas_totales=p_rondas,
    tiempo_validacion_segundos=p_validacion_segundos,reglas=clean_rules where id=p_sala;
  return jsonb_build_object('tiempo_segundos',p_tiempo_segundos,'rondas',p_rondas,
    'validacion_segundos',p_validacion_segundos,'reglas',clean_rules);
end;
$function$;
revoke all on function public.stop_configurar_sesion(text,text,uuid,integer,integer,integer,jsonb) from public;
grant execute on function public.stop_configurar_sesion(text,text,uuid,integer,integer,integer,jsonb) to anon, authenticated;

do $migration$
declare def text;
begin
  select pg_get_functiondef('public.stop_estado(text,text,uuid)'::regprocedure) into def;
  if position('''rules'',s.reglas' in def)=0 then
    def:=replace(def,$old$'validation_limit',s.tiempo_validacion_segundos,'winners'$old$,
      $new$'validation_limit',s.tiempo_validacion_segundos,'rules',s.reglas,'winners'$new$);
  end if;
  execute def;
end;
$migration$;
