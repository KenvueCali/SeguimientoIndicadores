-- Asignaciones manuales de puntos por usuario y categoría del ranking.
create table if not exists public.ajustes_puntos_admin (
  id bigint generated always as identity primary key,
  cedula text not null references public.usuarios(cedula) on delete cascade,
  categoria text not null check (categoria in ('indicadores','misiones','atenciones_increibles','sala_juegos')),
  puntos integer not null check (puntos > 0 and puntos <= 1000000),
  motivo text not null check (length(btrim(motivo)) between 3 and 300),
  mes text not null default to_char(now() at time zone 'America/Bogota','YYYY-MM'),
  creado_por text not null default 'Administrador',
  creado_en timestamptz not null default now()
);

create index if not exists ajustes_puntos_admin_mes_cedula_idx
  on public.ajustes_puntos_admin (mes, cedula);

alter table public.ajustes_puntos_admin enable row level security;
revoke all on public.ajustes_puntos_admin from anon, authenticated;

create or replace function public.admin_asignar_puntos_usuario(
  p_admin text, p_ced text, p_categoria text, p_puntos integer, p_motivo text
) returns jsonb
language plpgsql security definer set search_path to public, extensions
as $function$
declare v_nombre text; v_mes text := to_char(now() at time zone 'America/Bogota','YYYY-MM'); v_id bigint;
begin
  perform public._admin(p_admin);
  if p_ced is null or btrim(p_ced) = '' then raise exception 'Selecciona un usuario'; end if;
  if p_categoria not in ('indicadores','misiones','atenciones_increibles','sala_juegos') then raise exception 'Categoría de puntos no válida'; end if;
  if p_puntos is null or p_puntos < 1 or p_puntos > 1000000 then raise exception 'La cantidad debe estar entre 1 y 1.000.000 puntos'; end if;
  if p_motivo is null or length(btrim(p_motivo)) < 3 or length(btrim(p_motivo)) > 300 then raise exception 'Indica un motivo de 3 a 300 caracteres'; end if;
  select nombre into v_nombre from public.usuarios where cedula=btrim(p_ced) and coalesce(rol,'agente') <> 'creador';
  if v_nombre is null then raise exception 'El usuario no existe o no participa en el ranking'; end if;
  insert into public.ajustes_puntos_admin(cedula,categoria,puntos,motivo,mes,creado_por)
  values(btrim(p_ced),p_categoria,p_puntos,btrim(p_motivo),v_mes,'Administrador') returning id into v_id;
  return jsonb_build_object('id',v_id,'cedula',btrim(p_ced),'nombre',v_nombre,'categoria',p_categoria,'puntos',p_puntos,'mes',v_mes);
end;
$function$;
revoke all on function public.admin_asignar_puntos_usuario(text,text,text,integer,text) from public;
grant execute on function public.admin_asignar_puntos_usuario(text,text,text,integer,text) to anon, authenticated;

create or replace function public._ranking(p_mes text)
returns table(cedula text,nombre text,puntos bigint)
language sql security definer set search_path to public
as $function$
  select u.cedula,u.nombre,
    coalesce((select sum(i.puntos) from public.registros r join public.indicadores i on i.id=r.indicador_id where r.cedula=u.cedula and r.cumplido and to_char(r.fecha,'YYYY-MM')=p_mes),0)
    + coalesce((select sum(p.puntos) from public.postulaciones p where p.cedula=u.cedula and p.estado='aprobada' and p.mes=p_mes),0)
    + coalesce((select sum(mi.puntos) from public.misiones_completadas mc join public.misiones mi on mi.id=mc.mision_id where mc.cedula=u.cedula and mc.estado='aprobada' and to_char(mc.validada_en at time zone 'America/Bogota','YYYY-MM')=p_mes),0)
    + coalesce((select sum(sr.puntos) from public.sala_juegos_recompensas sr where sr.cedula=u.cedula and sr.mes=p_mes),0)
    + coalesce((select sum(ap.puntos) from public.ajustes_puntos_admin ap where ap.cedula=u.cedula and ap.mes=p_mes),0)
  from public.usuarios u where u.rol <> 'creador';
$function$;
notify pgrst,'reload schema';
