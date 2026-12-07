-- Permite al administrador ocultar o volver a publicar misiones sin borrar entregas ni puntos.
alter table public.misiones
  add column if not exists visible boolean not null default true;

create or replace function public.admin_mision_visibilidad_guardar(
  p_admin text, p_mision_id bigint, p_visible boolean
) returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._admin(p_admin);
  if p_mision_id is null or p_visible is null then
    raise exception 'Datos de visibilidad no válidos';
  end if;
  update public.misiones set visible = p_visible where id = p_mision_id;
  if not found then raise exception 'No se encontró la misión seleccionada'; end if;
end;
$$;

revoke all on function public.admin_mision_visibilidad_guardar(text,bigint,boolean) from public;
grant execute on function public.admin_mision_visibilidad_guardar(text,bigint,boolean) to anon, authenticated;

create or replace function public.listar_misiones(p_admin text default null, p_ced text default null)
returns json
language plpgsql
security definer
set search_path = public, extensions
as $function$
declare
  v_inicio_mes timestamptz;
  v_inicio_mes_siguiente timestamptz;
  v_es_admin boolean;
begin
  v_es_admin := public._es_admin(p_admin);
  v_inicio_mes := date_trunc('month', now() at time zone 'America/Bogota') at time zone 'America/Bogota';
  v_inicio_mes_siguiente := (date_trunc('month', now() at time zone 'America/Bogota') + interval '1 month') at time zone 'America/Bogota';
  return coalesce((
    select json_agg(json_build_object(
      'id',m.id,
      'titulo',coalesce(nullif(btrim(m.titulo),''),m.nombre),
      'nombre',coalesce(nullif(btrim(m.nombre),''),m.titulo),
      'descripcion',coalesce(m.descripcion,''),
      'puntos',coalesce(m.puntos,0),
      'fecha_inicio',m.fecha_inicio,
      'fecha_limite',m.fecha_limite,
      'creada',m.creada,
      'obligatoria',coalesce(m.obligatoria,false),
      'asignacion_tipo',coalesce(m.asignacion_tipo,'todos'),
      'asignados_cedulas',coalesce(m.asignados_cedulas,'{}'::text[]),
      'insignia_nombre',coalesce(nullif(btrim(m.insignia_nombre),''),'Insignia: '||coalesce(nullif(btrim(m.titulo),''),m.nombre)),
      'insignia_icono',coalesce(nullif(btrim(m.insignia_icono),''),'🏅'),
      'dificultad',coalesce(m.dificultad,'facil'),
      'visible',coalesce(m.visible,true),
      'estado_usuario',case when p_ced is not null then (select mc.estado from public.misiones_completadas mc where mc.mision_id=m.id and mc.cedula=p_ced limit 1) else null end,
      'validada_en',case when p_ced is not null then (select mc.validada_en from public.misiones_completadas mc where mc.mision_id=m.id and mc.cedula=p_ced and mc.estado='aprobada' limit 1) else null end,
      'validada_mes_actual',case when p_ced is not null then exists(select 1 from public.misiones_completadas mc where mc.mision_id=m.id and mc.cedula=p_ced and mc.estado='aprobada' and mc.validada_en>=v_inicio_mes and mc.validada_en<v_inicio_mes_siguiente) else false end,
      'completada',case when p_ced is not null then exists(select 1 from public.misiones_completadas mc where mc.mision_id=m.id and mc.cedula=p_ced and mc.estado='aprobada') else false end,
      'completados',coalesce((select json_agg(json_build_object(
        'cedula',mc.cedula,'nombre',coalesce(u.nombre,mc.cedula),
        'completada_en',mc.completada_en,'solicitada_en',mc.solicitada_en,'validada_en',mc.validada_en,
        'validada_mes_actual',(mc.validada_en>=v_inicio_mes and mc.validada_en<v_inicio_mes_siguiente)
      ) order by mc.validada_en desc nulls last)
      from public.misiones_completadas mc left join public.usuarios u on u.cedula=mc.cedula
      where mc.mision_id=m.id and mc.estado='aprobada'),'[]'::json),
      'pendientes_validacion',coalesce((select json_agg(json_build_object(
        'cedula',mc.cedula,'nombre',coalesce(u.nombre,mc.cedula),
        'nota',coalesce(mc.evidencia_nota,''),'solicitada_en',mc.solicitada_en
      )) from public.misiones_completadas mc left join public.usuarios u on u.cedula=mc.cedula
      where mc.mision_id=m.id and mc.estado='pendiente'),'[]'::json)
    ) order by m.creada desc nulls last,m.id desc)
    from public.misiones m
    where v_es_admin or (
      coalesce(m.visible,true)=true and (
        p_ced is null or coalesce(m.asignacion_tipo,'todos')<>'algunos'
        or p_ced=any(coalesce(m.asignados_cedulas,'{}'::text[]))
      )
    )
  ),'[]'::json);
end;
$function$;

revoke all on function public.listar_misiones(text,text) from public;
grant execute on function public.listar_misiones(text,text) to anon, authenticated;
notify pgrst, 'reload schema';
