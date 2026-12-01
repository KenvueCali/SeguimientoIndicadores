alter table public.misiones_propuestas add column if not exists dificultad text not null default 'facil';
alter table public.misiones_propuestas drop constraint if exists misiones_propuestas_dificultad_check;
alter table public.misiones_propuestas add constraint misiones_propuestas_dificultad_check check (dificultad in ('facil','medio','dificil','extremo'));

-- Exponer la dificultad en el RPC que consumen tanto administradores como participantes.
create or replace function public.listar_misiones(p_admin text default null, p_ced text default null)
returns json language plpgsql security definer set search_path to 'public','extensions'
as $function$
declare v_inicio_mes timestamptz; v_inicio_mes_siguiente timestamptz;
begin
 v_inicio_mes:=date_trunc('month',now() at time zone 'America/Bogota') at time zone 'America/Bogota';
 v_inicio_mes_siguiente:=(date_trunc('month',now() at time zone 'America/Bogota')+interval '1 month') at time zone 'America/Bogota';
 return coalesce((select json_agg(json_build_object(
  'id',m.id,'titulo',coalesce(nullif(btrim(m.titulo),''),m.nombre),'nombre',coalesce(nullif(btrim(m.nombre),''),m.titulo),
  'descripcion',coalesce(m.descripcion,''),'puntos',coalesce(m.puntos,0),'fecha_inicio',m.fecha_inicio,'fecha_limite',m.fecha_limite,'creada',m.creada,
  'obligatoria',coalesce(m.obligatoria,false),'asignacion_tipo',coalesce(m.asignacion_tipo,'todos'),'asignados_cedulas',coalesce(m.asignados_cedulas,'{}'::text[]),
  'insignia_nombre',coalesce(nullif(btrim(m.insignia_nombre),''),'Insignia: '||coalesce(nullif(btrim(m.titulo),''),m.nombre)),
  'insignia_icono',coalesce(nullif(btrim(m.insignia_icono),''),'🏅'),'dificultad',coalesce(m.dificultad,'facil'),
  'estado_usuario',case when p_ced is not null then (select mc.estado from public.misiones_completadas mc where mc.mision_id=m.id and mc.cedula=p_ced limit 1) else null end,
  'validada_en',case when p_ced is not null then (select mc.validada_en from public.misiones_completadas mc where mc.mision_id=m.id and mc.cedula=p_ced and mc.estado='aprobada' limit 1) else null end,
  'validada_mes_actual',case when p_ced is not null then exists(select 1 from public.misiones_completadas mc where mc.mision_id=m.id and mc.cedula=p_ced and mc.estado='aprobada' and mc.validada_en>=v_inicio_mes and mc.validada_en<v_inicio_mes_siguiente) else false end,
  'completada',case when p_ced is not null then exists(select 1 from public.misiones_completadas mc where mc.mision_id=m.id and mc.cedula=p_ced and mc.estado='aprobada') else false end,
  'completados',coalesce((select json_agg(json_build_object('cedula',mc.cedula,'nombre',coalesce(u.nombre,mc.cedula),'completada_en',mc.completada_en,'solicitada_en',mc.solicitada_en,'validada_en',mc.validada_en,'validada_mes_actual',(mc.validada_en>=v_inicio_mes and mc.validada_en<v_inicio_mes_siguiente)) order by mc.validada_en desc nulls last) from public.misiones_completadas mc left join public.usuarios u on u.cedula=mc.cedula where mc.mision_id=m.id and mc.estado='aprobada'),'[]'::json),
  'pendientes_validacion',coalesce((select json_agg(json_build_object('cedula',mc.cedula,'nombre',coalesce(u.nombre,mc.cedula),'nota',coalesce(mc.evidencia_nota,''),'solicitada_en',mc.solicitada_en)) from public.misiones_completadas mc left join public.usuarios u on u.cedula=mc.cedula where mc.mision_id=m.id and mc.estado='pendiente'),'[]'::json)
 ) order by m.creada desc nulls last,m.id desc) from public.misiones m
 where public._es_admin(p_admin) or p_ced is null or coalesce(m.asignacion_tipo,'todos')<>'algunos' or p_ced=any(coalesce(m.asignados_cedulas,'{}'::text[]))), '[]'::json);
end;$function$;

create or replace function public.creador_proponer_mision(p_ced text,p_clave text,p jsonb)
returns text language plpgsql security definer set search_path to 'public','extensions'
as $function$
declare nom text;pid text;t text;pts int;ini timestamptz;fin timestamptz;tipo text;ceds text[];dif text;
begin
 nom:=_creador(p_ced,p_clave);t:=left(btrim(coalesce(p->>'titulo','')),120);
 if t='' then raise exception 'Falta el nombre de la misión';end if;
 pts:=coalesce(nullif(p->>'puntos','')::int,0);if pts<=0 then raise exception 'Los puntos deben ser mayores a 0';end if;
 ini:=nullif(p->>'fecha_inicio','')::timestamptz;fin:=nullif(p->>'fecha_limite','')::timestamptz;
 if ini is not null and fin is not null and fin<=ini then raise exception 'La fecha de fin debe ser posterior a la de inicio';end if;
 dif:=coalesce(p->>'dificultad','');if dif not in ('facil','medio','dificil','extremo') then raise exception 'Selecciona una dificultad válida para la misión';end if;
 tipo:=case when p->>'asignacion_tipo'='algunos' then 'algunos' else 'todos' end;
 ceds:=array(select jsonb_array_elements_text(coalesce(p->'asignados_cedulas','[]'::jsonb)));
 if tipo='algunos' and cardinality(ceds)=0 then raise exception 'Selecciona al menos una persona para asignar la misión';end if;
 pid:=coalesce(nullif(p->>'prop_id',''),'prop_'||extract(epoch from now())::bigint||'_'||substr(md5(random()::text),1,4));
 insert into misiones_propuestas(prop_id,titulo,descripcion,puntos,fecha_inicio,fecha_limite,obligatoria,asignacion_tipo,asignados_cedulas,insignia_nombre,insignia_icono,dificultad,creador_ced,creador_nombre)
 values(pid,t,left(coalesce(p->>'descripcion',''),600),pts,ini,fin,coalesce((p->>'obligatoria')::boolean,false),tipo,ceds,left(nullif(btrim(coalesce(p->>'insignia_nombre','')),''),80),coalesce(nullif(btrim(coalesce(p->>'insignia_icono','')),''),'🏅'),dif,p_ced,nom)
 on conflict(prop_id) do nothing;return pid;
end;$function$;

create or replace function public.admin_resolver_propuesta(p_admin text,p_prop_id text,p_aprobar boolean)
returns jsonb language plpgsql security definer set search_path to 'public','extensions'
as $function$
declare pr public.misiones_propuestas;mid bigint;
begin
 perform _admin(p_admin);select * into pr from misiones_propuestas where prop_id=p_prop_id for update;
 if not found then raise exception 'La propuesta no existe';end if;
 if pr.estado<>'pendiente' then raise exception 'La propuesta ya fue resuelta';end if;
 if p_aprobar then
  insert into misiones(titulo,nombre,descripcion,puntos,inicio,fecha_inicio,fecha_limite,obligatoria,asignacion_tipo,asignados_cedulas,insignia_nombre,insignia_icono,dificultad)
  values(pr.titulo,pr.titulo,pr.descripcion,pr.puntos,coalesce(pr.fecha_inicio,now()),pr.fecha_inicio,pr.fecha_limite,pr.obligatoria,pr.asignacion_tipo,pr.asignados_cedulas,coalesce(pr.insignia_nombre,'Insignia: '||pr.titulo),coalesce(pr.insignia_icono,'🏅'),coalesce(pr.dificultad,'facil'))
  returning id into mid;
 end if;
 update misiones_propuestas set estado=case when p_aprobar then 'aprobada' else 'rechazada' end,resuelta_en=now(),mision_id=mid where prop_id=p_prop_id;
 return jsonb_build_object('estado',case when p_aprobar then 'aprobada' else 'rechazada' end,'mision_id',mid);
end;$function$;