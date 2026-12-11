-- Control diario de puntos de STOP: máximo automático de 100 puntos por usuario.
-- El excedente se conserva como solicitud administrativa. No recalcula ni borra puntos anteriores.

create table if not exists public.stop_solicitudes_puntos (
  id uuid primary key default gen_random_uuid(),
  cedula text not null references public.usuarios(cedula),
  sala_id uuid not null,
  partida_id uuid references public.sala_juegos_partidas(id) on delete set null,
  puntos_prometidos integer not null check (puntos_prometidos >= 0),
  puntos_otorgados integer not null default 0 check (puntos_otorgados >= 0),
  puntos_pendientes integer not null default 0 check (puntos_pendientes >= 0),
  fecha_local date not null,
  mes text not null,
  estado text not null default 'sin_excedente' check (estado in ('pendiente','aprobada','rechazada','sin_excedente')),
  motivo_admin text,
  resuelta_por text,
  resuelta_en timestamptz,
  creada_en timestamptz not null default now(),
  constraint stop_solicitudes_puntos_sala_usuario_uniq unique (sala_id,cedula),
  constraint stop_solicitudes_puntos_sumas_chk check (puntos_prometidos = puntos_otorgados + puntos_pendientes)
);
create index if not exists stop_solicitudes_puntos_fecha_idx on public.stop_solicitudes_puntos(cedula,fecha_local);
create index if not exists stop_solicitudes_puntos_estado_idx on public.stop_solicitudes_puntos(estado,creada_en desc);
create index if not exists stop_solicitudes_puntos_partida_idx on public.stop_solicitudes_puntos(partida_id);
alter table public.stop_solicitudes_puntos enable row level security;
revoke all on public.stop_solicitudes_puntos from anon, authenticated;

create or replace function public.stop_admin_solicitudes_estado(p_admin text)
returns jsonb language plpgsql security definer set search_path to 'public','extensions'
as $function$
declare v_result jsonb;
begin
  perform public._admin(p_admin);
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',s.id,'cedula',s.cedula,'nombre',u.nombre,
    'sala_id',s.sala_id,'partida_id',s.partida_id,
    'puntos_prometidos',s.puntos_prometidos,'puntos_otorgados',s.puntos_otorgados,
    'puntos_pendientes',s.puntos_pendientes,'fecha_local',s.fecha_local,
    'mes',s.mes,'estado',s.estado,'motivo_admin',s.motivo_admin,
    'creada_en',s.creada_en,'resuelta_en',s.resuelta_en,'resuelta_por',s.resuelta_por
  ) order by case when s.estado='pendiente' then 0 else 1 end,s.creada_en desc),'[]'::jsonb)
  into v_result
  from public.stop_solicitudes_puntos s
  join public.usuarios u on u.cedula=s.cedula;
  return coalesce(v_result,'[]'::jsonb);
end;
$function$;

create or replace function public.stop_admin_solicitud_resolver(
  p_admin text,p_solicitud uuid,p_aprobar boolean,p_motivo text default null
)
returns jsonb language plpgsql security definer set search_path to 'public','extensions'
as $function$
declare v public.stop_solicitudes_puntos%rowtype;
begin
  perform public._admin(p_admin);
  select * into v from public.stop_solicitudes_puntos where id=p_solicitud for update;
  if v.id is null then raise exception 'No se encontró la solicitud'; end if;
  if v.estado<>'pendiente' then raise exception 'Esta solicitud ya fue resuelta'; end if;
  if p_aprobar then
    insert into public.ajustes_puntos_admin(cedula,categoria,puntos,motivo,mes,creado_por)
    values(v.cedula,'sala_juegos',v.puntos_pendientes,
      left('Excedente aprobado de STOP: '||coalesce(p_motivo,'aprobación administrativa'),300),
      v.mes,p_admin);
  end if;
  update public.stop_solicitudes_puntos
  set estado=case when p_aprobar then 'aprobada' else 'rechazada' end,
      motivo_admin=nullif(btrim(coalesce(p_motivo,'')),''),
      resuelta_por=p_admin,resuelta_en=now()
  where id=p_solicitud;
  return jsonb_build_object('id',p_solicitud,'estado',case when p_aprobar then 'aprobada' else 'rechazada' end,
    'puntos_aprobados',case when p_aprobar then v.puntos_pendientes else 0 end);
end;
$function$;

-- Mantiene el cálculo original de respuestas, votos, rondas y podio.
-- Solo sustituye la acreditación de premios por la aplicación del tope diario.
do $migration$
declare v_def text; v_start integer; v_end integer; v_old text; v_new text;
begin
  v_def:=pg_get_functiondef('public.stop_votar(text,text,uuid,text,text,boolean)'::regprocedure);
  if position('v_stop_daily integer' in v_def)>0 then return; end if;
  v_def:=replace(v_def,'  summary jsonb;','  summary jsonb;'||E'\n  v_stop_daily integer:=0;\n  v_stop_granted integer:=0;\n  v_stop_pending integer:=0;\n  v_stop_date date;');
  if position('v_stop_granted integer' in v_def)=0 then raise exception 'No se pudo preparar stop_votar'; end if;
  v_start:=strpos(v_def,'        if cardinality(winners)>0 and s.puntos_ganador>0 then');
  if v_start=0 then raise exception 'No se encontró el bloque de recompensas de STOP'; end if;
  v_end:=strpos(substr(v_def,v_start),'        end if;');
  if v_end=0 then raise exception 'No se encontró el cierre del bloque de recompensas de STOP'; end if;
  v_end:=v_start+v_end+length('        end if;')-2;
  v_old:=substr(v_def,v_start,v_end-v_start+1);
  v_new:=$block$
        if cardinality(winners)>0 and s.puntos_ganador>0 then
          month_key:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
          v_stop_date:=(now() at time zone 'America/Bogota')::date;
          foreach winner_ced in array winners loop
            perform pg_advisory_xact_lock(hashtext('stop-points:'||winner_ced));
            select coalesce(sum(sp.puntos_otorgados),0)::integer into v_stop_daily
            from public.stop_solicitudes_puntos sp
            where sp.cedula=winner_ced and sp.fecha_local=v_stop_date;
            v_stop_granted:=least(s.puntos_ganador,greatest(0,100-v_stop_daily));
            v_stop_pending:=greatest(0,s.puntos_ganador-v_stop_granted);
            insert into public.sala_juegos_partidas(cedula,iniciada_en,finalizada_en,puntaje,puntos_otorgados)
            select winner_ced,s.iniciada_en,now(),least(j.puntos_sesion,500),v_stop_granted
            from public.stop_jugadores j where j.sala_id=p_sala and j.cedula=winner_ced
            returning id into partida;
            if v_stop_granted>0 then
              insert into public.sala_juegos_recompensas(cedula,partida_id,mes,puntos)
              values(winner_ced,partida,month_key,v_stop_granted);
            end if;
            insert into public.stop_solicitudes_puntos(
              cedula,sala_id,partida_id,puntos_prometidos,puntos_otorgados,puntos_pendientes,fecha_local,mes,estado
            ) values(
              winner_ced,p_sala,partida,s.puntos_ganador,v_stop_granted,v_stop_pending,v_stop_date,month_key,
              case when v_stop_pending>0 then 'pendiente' else 'sin_excedente' end
            );
          end loop;
        end if;
  $block$;
  v_def:=replace(v_def,v_old,v_new);
  if position('stop_solicitudes_puntos' in v_def)=0 then raise exception 'No se pudo insertar el control diario'; end if;
  execute v_def;
end;
$migration$;

grant execute on function public.stop_admin_solicitudes_estado(text) to anon,authenticated;
grant execute on function public.stop_admin_solicitud_resolver(text,uuid,boolean,text) to anon,authenticated;
