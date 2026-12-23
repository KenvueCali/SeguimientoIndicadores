-- KINGO: monthly seasons, immutable monthly ranking snapshots and clean game progress.
-- All timestamps and month boundaries use the operation's America/Bogota timezone.

create extension if not exists pg_cron with schema pg_catalog;

create table if not exists public.kingo_cierres_mensuales (
  mes text primary key check (mes ~ '^20[0-9]{2}-(0[1-9]|1[0-2])$'),
  cerrado_en timestamptz not null default now(),
  total_usuarios integer not null default 0,
  usuarios_con_puntos integer not null default 0,
  puntos_totales bigint not null default 0,
  resumen jsonb not null default '{}'::jsonb,
  ranking jsonb not null default '[]'::jsonb,
  juegos jsonb not null default '{}'::jsonb
);

alter table public.kingo_cierres_mensuales enable row level security;
revoke all on public.kingo_cierres_mensuales from public, anon, authenticated;

-- Keep puzzle completions as history while allowing one completion per level and month.
alter table public.rompecabezas_completados add column if not exists mes text;
update public.rompecabezas_completados
set mes=to_char(completado_en at time zone 'America/Bogota','YYYY-MM')
where mes is null;
alter table public.rompecabezas_completados
  alter column mes set default to_char(now() at time zone 'America/Bogota','YYYY-MM');
alter table public.rompecabezas_completados alter column mes set not null;

alter table public.rompecabezas_completados
  drop constraint if exists rompecabezas_completados_pkey;
alter table public.rompecabezas_completados
  add constraint rompecabezas_completados_pkey primary key (cedula,nivel_id,mes);

create index if not exists rompecabezas_completados_mes_idx
  on public.rompecabezas_completados (mes,cedula);

create or replace function public._puntos_juegos_mes(p_ced text, p_mes text)
returns bigint
language sql
stable
set search_path to 'public'
as $function$
  select
    coalesce((
      select sum(sr.puntos)::bigint
      from public.sala_juegos_recompensas sr
      where sr.cedula=p_ced
        and sr.mes=p_mes
        and not exists (
          select 1 from public.rompecabezas_completados rc
          where rc.partida_id=sr.partida_id
        )
    ),0)
    +
    coalesce((
      select sum(rc.puntos+rc.legacy_extra_puntos)::bigint
      from public.rompecabezas_completados rc
      where rc.cedula=p_ced and rc.mes=p_mes
    ),0);
$function$;

create or replace function public.rompecabezas_finalizar(
  p_ced text, p_clave text, p_intento uuid, p_solucion integer[]
)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare
  v_attempt public.rompecabezas_intentos%rowtype;
  v_reward integer:=0;
  v_promised integer:=0;
  v_pending integer:=0;
  v_request uuid;
  v_partida uuid;
  v_already boolean:=false;
  v_elapsed integer;
  v_total integer;
  v_daily integer:=0;
  v_remaining integer:=0;
  v_month text:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
begin
  perform public._user(p_ced,p_clave);
  if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then
    raise exception 'El perfil creador no participa en la Sala de juegos';
  end if;
  perform pg_advisory_xact_lock(hashtext('rompecabezas:'||p_ced));
  select * into v_attempt from public.rompecabezas_intentos
  where id=p_intento and cedula=p_ced and finalizada_en is null for update;
  if v_attempt.id is null then raise exception 'La partida no existe o ya fue cerrada'; end if;
  if coalesce(array_length(p_solucion,1),0)<>v_attempt.piezas
     or exists(select 1 from unnest(p_solucion) with ordinality as s(pieza,posicion)
       where s.pieza is null or s.pieza<>s.posicion-1) then
    raise exception 'El tablero no tiene todas las fichas en su posición correcta';
  end if;
  v_elapsed:=extract(epoch from(clock_timestamp()-v_attempt.iniciada_en));
  if v_elapsed<greatest(8,ceil(v_attempt.piezas*0.55)::integer) then
    raise exception 'Sigue armando el rompecabezas antes de reclamar los puntos';
  end if;
  if v_elapsed>14400 then raise exception 'La partida expiró. Inicia una nueva partida'; end if;

  v_already:=exists(
    select 1 from public.rompecabezas_completados
    where cedula=p_ced and nivel_id=v_attempt.nivel_id and mes=v_month
  );
  if not v_already then
    select coalesce(sum(c.puntos),0)::integer into v_daily
    from public.rompecabezas_completados c
    where c.cedula=p_ced
      and (c.completado_en at time zone 'America/Bogota')::date=(now() at time zone 'America/Bogota')::date;
    v_remaining:=greatest(0,100-v_daily);
    v_promised:=greatest(0,v_attempt.puntos_configurados);
    v_reward:=least(v_promised,v_remaining);
    v_pending:=greatest(0,v_promised-v_reward);

    insert into public.sala_juegos_partidas(cedula,iniciada_en,finalizada_en,puntaje,puntos_otorgados,nivel_id,es_repeticion)
    values(p_ced,v_attempt.iniciada_en,now(),1,v_reward,null,false) returning id into v_partida;
    if v_reward>0 then
      insert into public.sala_juegos_recompensas(cedula,partida_id,mes,puntos)
      values(p_ced,v_partida,v_month,v_reward);
    end if;
    insert into public.rompecabezas_completados(cedula,nivel_id,imagen_id,intento_id,puntos,partida_id,legacy_extra_puntos,mes)
    values(p_ced,v_attempt.nivel_id,v_attempt.imagen_id,p_intento,v_reward,v_partida,0,v_month);
    if v_pending>0 then
      insert into public.rompecabezas_solicitudes_puntos(
        cedula,intento_id,nivel_id,puntos_prometidos,puntos_otorgados,puntos_pendientes,mes
      ) values(p_ced,p_intento,v_attempt.nivel_id,v_promised,v_reward,v_pending,v_month)
      returning id into v_request;
    end if;
  end if;
  update public.rompecabezas_intentos set finalizada_en=now(),puntos_otorgados=v_reward where id=p_intento;
  select coalesce(sum(puntos),0) into v_total
  from public.sala_juegos_recompensas where cedula=p_ced and mes=v_month;
  select v_total+coalesce(sum(puntos),0) into v_total
  from public.ajustes_puntos_admin
  where cedula=p_ced and mes=v_month and categoria='sala_juegos'
    and motivo like 'Excedente aprobado de rompecabezas:%';
  select coalesce(sum(c.puntos),0)::integer into v_daily
  from public.rompecabezas_completados c
  where c.cedula=p_ced
    and (c.completado_en at time zone 'America/Bogota')::date=(now() at time zone 'America/Bogota')::date;
  return jsonb_build_object(
    'completed',true,'already_completed',v_already,'points_earned',v_reward,
    'points_promised',v_promised,'points_pending',v_pending,'request_id',v_request,
    'points_total',coalesce(v_total,0),'points_today',v_daily,
    'daily_points_remaining',greatest(0,100-v_daily),'elapsed_seconds',v_elapsed
  );
end;
$function$;

create or replace function public.rompecabezas_usuario_estado(p_ced text,p_clave text)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare v_month text:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
begin
  perform public._user(p_ced,p_clave);
  if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then
    raise exception 'El perfil creador no participa en la Sala de juegos';
  end if;
  return jsonb_build_object(
    'levels',coalesce((
      select jsonb_agg(jsonb_build_object(
        'id',n.id,'name',n.nombre,'order',n.orden,'pieces',n.piezas,'points',n.puntos,
        'images_count',(select count(*) from public.rompecabezas_imagenes i where i.nivel_id=n.id and i.activa),
        'completed',exists(select 1 from public.rompecabezas_completados c where c.cedula=p_ced and c.nivel_id=n.id and c.mes=v_month),
        'completed_at',(select c.completado_en from public.rompecabezas_completados c where c.cedula=p_ced and c.nivel_id=n.id and c.mes=v_month),
        'has_progress',exists(select 1 from public.rompecabezas_intentos a where a.cedula=p_ced and a.nivel_id=n.id and a.finalizada_en is null and a.iniciada_en>now()-interval '4 hours'),
        'progress_saved_at',(select max(a.guardado_en) from public.rompecabezas_intentos a where a.cedula=p_ced and a.nivel_id=n.id and a.finalizada_en is null and a.iniciada_en>now()-interval '4 hours')
      ) order by n.orden,n.creado_en)
      from public.rompecabezas_niveles n where n.activa
    ),'[]'::jsonb),
    'completed_count',(select count(*) from public.rompecabezas_completados where cedula=p_ced and mes=v_month),
    'points_total',
      (select coalesce(sum(puntos),0) from public.sala_juegos_recompensas where cedula=p_ced and mes=v_month)
      +(select coalesce(sum(puntos),0) from public.ajustes_puntos_admin
        where cedula=p_ced and mes=v_month and categoria='sala_juegos'
          and motivo like 'Excedente aprobado de rompecabezas:%'),
    'points_today',(select coalesce(sum(c.puntos),0) from public.rompecabezas_completados c
      where c.cedula=p_ced and (c.completado_en at time zone 'America/Bogota')::date=(now() at time zone 'America/Bogota')::date),
    'daily_points_remaining',greatest(0,100-(select coalesce(sum(c.puntos),0) from public.rompecabezas_completados c
      where c.cedula=p_ced and (c.completado_en at time zone 'America/Bogota')::date=(now() at time zone 'America/Bogota')::date))
  );
end;
$function$;

create or replace function public.kingo__cerrar_mes(p_mes text)
returns boolean
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare
  v_today date:=(now() at time zone 'America/Bogota')::date;
  v_start date;
  v_end date;
  v_ranking jsonb;
  v_juegos jsonb;
  v_total_usuarios integer;
  v_usuarios_con_puntos integer;
  v_puntos_totales bigint;
  v_top jsonb;
begin
  if p_mes is null or p_mes !~ '^20[0-9]{2}-(0[1-9]|1[0-2])$' then
    raise exception 'Mes inválido. Usa YYYY-MM';
  end if;
  v_start:=to_date(p_mes||'-01','YYYY-MM-DD');
  if to_char(v_start,'YYYY-MM')<>p_mes or v_start>=date_trunc('month',v_today::timestamp)::date then
    raise exception 'Solo se puede cerrar un mes calendario que ya terminó';
  end if;
  v_end:=(v_start+interval '1 month')::date;
  perform pg_advisory_xact_lock(hashtext('kingo-cierre-mensual'));
  if exists(select 1 from public.kingo_cierres_mensuales where mes=p_mes) then
    return false;
  end if;

  with ranked as (
    select x.cedula,x.nombre,x.puntos,
      row_number() over(order by x.puntos desc,x.nombre asc)::integer as posicion,
      coalesce(u.avatar_icono,'🙂') as avatar_icono,u.avatar_id,u.avatar_config,ue.equipo
    from public._ranking(p_mes) x
    join public.usuarios u on u.cedula=x.cedula
    left join public.usuario_equipos ue on ue.cedula=x.cedula
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'posicion',posicion,'cedula',cedula,'nombre',nombre,'equipo',equipo,
    'puntos',puntos,'avatar_icono',avatar_icono,'avatar_id',avatar_id,'avatar_config',avatar_config,
    'desglose',jsonb_build_object(
      'indicadores',coalesce((select sum(i.puntos) from public.registros r join public.indicadores i on i.id=r.indicador_id
        where r.cedula=ranked.cedula and r.cumplido and r.fecha>=v_start and r.fecha<v_end),0),
      'atenciones',coalesce((select sum(p.puntos) from public.postulaciones p where p.cedula=ranked.cedula and p.estado='aprobada' and p.mes=p_mes),0),
      'misiones',coalesce((select sum(mi.puntos) from public.misiones_completadas mc join public.misiones mi on mi.id=mc.mision_id
        where mc.cedula=ranked.cedula and mc.estado='aprobada'
          and mc.validada_en>=v_start::timestamp at time zone 'America/Bogota'
          and mc.validada_en<v_end::timestamp at time zone 'America/Bogota'),0),
      'sala_juegos',coalesce((select sum(sr.puntos) from public.sala_juegos_recompensas sr
        where sr.cedula=ranked.cedula and sr.mes=p_mes
          and not exists(select 1 from public.rompecabezas_completados rc where rc.partida_id=sr.partida_id)),0),
      'rompecabezas',coalesce((select sum(rc.puntos+rc.legacy_extra_puntos) from public.rompecabezas_completados rc
        where rc.cedula=ranked.cedula and rc.mes=p_mes),0),
      'bonos_finalizacion',coalesce((select sum(bf.puntos) from public.sala_juegos_bonos_finalizacion bf
        where bf.cedula=ranked.cedula and bf.otorgado_en>=v_start::timestamp at time zone 'America/Bogota'
          and bf.otorgado_en<v_end::timestamp at time zone 'America/Bogota'),0),
      'mecanografia',coalesce((select sum(mr.puntos) from public.mecanografia_recompensas mr
        where mr.cedula=ranked.cedula and mr.mes=p_mes),0),
      'ajustes_admin',coalesce((select sum(ap.puntos) from public.ajustes_puntos_admin ap
        where ap.cedula=ranked.cedula and ap.mes=p_mes),0),
      'ruleta',public.ruleta_puntos_mes(ranked.cedula,p_mes)
    )
  ) order by posicion),'[]'::jsonb),
  count(*),count(*) filter(where puntos>0),coalesce(sum(puntos),0),
  (select to_jsonb(r) from ranked r order by r.posicion limit 1)
  into v_ranking,v_total_usuarios,v_usuarios_con_puntos,v_puntos_totales,v_top
  from ranked;

  select jsonb_build_object(
    'flappy',coalesce((select jsonb_agg(jsonb_build_object('cedula',x.cedula,'nombre',u.nombre,'partidas',x.partidas,'mejor_puntaje',x.mejor_puntaje,'puntos',x.puntos) order by x.puntos desc,x.nombre)
      from (
        select sp.cedula,count(*)::integer partidas,max(sp.puntaje)::integer mejor_puntaje,sum(sp.puntos_otorgados)::integer puntos,max(u.nombre) nombre
        from public.sala_juegos_partidas sp join public.usuarios u on u.cedula=sp.cedula
        where sp.finalizada_en>=v_start::timestamp at time zone 'America/Bogota'
          and sp.finalizada_en<v_end::timestamp at time zone 'America/Bogota'
          and not exists(select 1 from public.rompecabezas_completados rc where rc.partida_id=sp.id)
        group by sp.cedula
      ) x join public.usuarios u on u.cedula=x.cedula),'[]'::jsonb),
    'rompecabezas',coalesce((select jsonb_agg(jsonb_build_object('cedula',x.cedula,'nombre',u.nombre,'niveles',x.niveles,'puntos',x.puntos) order by x.puntos desc,x.nombre)
      from (select rc.cedula,count(*)::integer niveles,sum(rc.puntos+rc.legacy_extra_puntos)::integer puntos,max(u.nombre) nombre
        from public.rompecabezas_completados rc join public.usuarios u on u.cedula=rc.cedula
        where rc.mes=p_mes group by rc.cedula) x join public.usuarios u on u.cedula=x.cedula),'[]'::jsonb),
    'mecanografia',coalesce((select jsonb_agg(jsonb_build_object('cedula',x.cedula,'nombre',u.nombre,'sesiones',x.sesiones,'puntos',x.puntos) order by x.puntos desc,x.nombre)
      from (select ms.cedula,count(*)::integer sesiones,sum(mr.puntos)::integer puntos,max(u.nombre) nombre
        from public.mecanografia_recompensas mr join public.mecanografia_sesiones ms on ms.id=mr.sesion_id
        join public.usuarios u on u.cedula=mr.cedula where mr.mes=p_mes group by ms.cedula) x
        join public.usuarios u on u.cedula=x.cedula),'[]'::jsonb),
    'stop',coalesce((select jsonb_agg(jsonb_build_object('cedula',x.cedula,'nombre',u.nombre,'solicitudes',x.solicitudes,'puntos',x.puntos) order by x.puntos desc,x.nombre)
      from (select s.cedula,count(*)::integer solicitudes,sum(s.puntos_otorgados)::integer puntos,max(u.nombre) nombre
        from public.stop_solicitudes_puntos s join public.usuarios u on u.cedula=s.cedula
        where s.mes=p_mes group by s.cedula) x join public.usuarios u on u.cedula=x.cedula),'[]'::jsonb),
    'papa_caliente',coalesce((select jsonb_agg(jsonb_build_object('cedula',x.cedula,'nombre',u.nombre,'partidas',x.partidas,'puntos',x.puntos) order by x.puntos desc,x.nombre)
      from (select pr.cedula,count(*)::integer partidas,sum(pr.puntos)::integer puntos,max(u.nombre) nombre
        from public.papa_caliente_resultados pr join public.usuarios u on u.cedula=pr.cedula
        where pr.acreditado_en>=v_start::timestamp at time zone 'America/Bogota'
          and pr.acreditado_en<v_end::timestamp at time zone 'America/Bogota'
        group by pr.cedula) x join public.usuarios u on u.cedula=x.cedula),'[]'::jsonb),
    'ruleta',coalesce((select jsonb_agg(jsonb_build_object('cedula',x.cedula,'nombre',u.nombre,'giros',x.giros,'puntos',x.puntos) order by x.puntos desc,x.nombre)
      from (select rp.cedula,count(*)::integer giros,coalesce(sum(rp.puntos_delta),0)::integer puntos,max(u.nombre) nombre
        from public.ruleta_participaciones rp join public.usuarios u on u.cedula=rp.cedula
        where rp.fecha_local>=v_start and rp.fecha_local<v_end group by rp.cedula) x
        join public.usuarios u on u.cedula=x.cedula),'[]'::jsonb),
    'acertijos',coalesce((select jsonb_agg(jsonb_build_object('cedula',x.cedula,'nombre',u.nombre,'intentos',x.intentos,'aciertos',x.aciertos) order by x.aciertos desc,x.nombre)
      from (select ai.cedula,count(*)::integer intentos,count(*) filter(where ai.correcto)::integer aciertos,max(u.nombre) nombre
        from public.kingo_acertijo_intentos ai join public.usuarios u on u.cedula=ai.cedula
        where ai.creado_en>=v_start::timestamp at time zone 'America/Bogota'
          and ai.creado_en<v_end::timestamp at time zone 'America/Bogota' group by ai.cedula) x
        join public.usuarios u on u.cedula=x.cedula),'[]'::jsonb),
    'simon_dice',coalesce((select jsonb_agg(jsonb_build_object('cedula',p.cedula,'nombre',u.nombre,'etapa',p.etapa_actual,'completado',p.completado,'puntos',p.puntos_otorgados) order by p.puntos_otorgados desc,u.nombre)
      from public.simon_dice_progreso p join public.usuarios u on u.cedula=p.cedula
      where p.actualizado_en>=v_start::timestamp at time zone 'America/Bogota'
        and p.actualizado_en<v_end::timestamp at time zone 'America/Bogota'),'[]'::jsonb)
  ) into v_juegos;

  insert into public.kingo_cierres_mensuales(mes,total_usuarios,usuarios_con_puntos,puntos_totales,resumen,ranking,juegos)
  values(
    p_mes,v_total_usuarios,v_usuarios_con_puntos,v_puntos_totales,
    jsonb_build_object('top',coalesce(v_top,'{}'::jsonb),'cierre','Cierre mensual automático','zona_horaria','America/Bogota'),
    v_ranking,coalesce(v_juegos,'{}'::jsonb)
  );

  -- Reset only player progress. Game definitions, images, levels, missions and all match/session ledgers remain.
  update public.sala_juegos_records
  set mejor_puntaje=0,ultimo_puntaje=0,partidas=0,puntos_acumulados=0,
      actualizado_en=now(),mejorado_en=null;
  delete from public.sala_juegos_progreso_niveles;
  delete from public.sala_juegos_progreso_mundos;

  update public.simon_dice_progreso
  set etapa_actual=0,checkpoints='{}'::jsonb,respondio_correcto=false,
      completado=false,puntos_otorgados=0,actualizado_en=now();
  delete from public.simon_dice_asignaciones;

  update public.game_user_progress
  set current_zone_id=null,player_state='{}'::jsonb,game_points=0,last_event_at=null,updated_at=now();
  update public.game_user_missions
  set status='available',objective_state='{}'::jsonb,hints_used=0,
      accepted_at=null,completed_at=null,updated_at=now();

  -- An unfinished puzzle cannot carry its board into a new monthly season.
  update public.rompecabezas_intentos
  set finalizada_en=now()
  where finalizada_en is null
    and iniciada_en < (v_end::timestamp at time zone 'America/Bogota');

  return true;
end;
$function$;

create or replace function public.kingo_cierre_mensual_automatico()
returns boolean
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare
  v_today date:=(now() at time zone 'America/Bogota')::date;
  v_previous_month text;
begin
  -- Run only on day 1 or 2 in Colombia, so deploying this migration mid-month
  -- never closes a still-open month. Day 2 is a recovery window for a missed run.
  if extract(day from v_today) not in (1,2) then return false; end if;
  v_previous_month:=to_char((date_trunc('month',v_today::timestamp)-interval '1 month')::date,'YYYY-MM');
  return public.kingo__cerrar_mes(v_previous_month);
end;
$function$;

create or replace function public.admin_listar_cierres_mensuales(p_admin text)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
begin
  perform public._admin(p_admin);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'mes',mes,'cerrado_en',cerrado_en,'total_usuarios',total_usuarios,
      'usuarios_con_puntos',usuarios_con_puntos,'puntos_totales',puntos_totales,'resumen',resumen
    ) order by mes desc)
    from public.kingo_cierres_mensuales
  ),'[]'::jsonb);
end;
$function$;

create or replace function public.admin_obtener_cierre_mensual(p_admin text,p_mes text)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare v_result jsonb;
begin
  perform public._admin(p_admin);
  select jsonb_build_object(
    'mes',mes,'cerrado_en',cerrado_en,'total_usuarios',total_usuarios,
    'usuarios_con_puntos',usuarios_con_puntos,'puntos_totales',puntos_totales,
    'resumen',resumen,'ranking',ranking,'juegos',juegos
  ) into v_result
  from public.kingo_cierres_mensuales where mes=p_mes;
  if v_result is null then raise exception 'No existe un cierre archivado para ese mes'; end if;
  return v_result;
end;
$function$;

revoke all on function public.kingo__cerrar_mes(text) from public,anon,authenticated;
revoke all on function public.kingo_cierre_mensual_automatico() from public,anon,authenticated;
revoke all on function public.admin_listar_cierres_mensuales(text) from public;
revoke all on function public.admin_obtener_cierre_mensual(text,text) from public;
grant execute on function public.admin_listar_cierres_mensuales(text) to anon,authenticated;
grant execute on function public.admin_obtener_cierre_mensual(text,text) to anon,authenticated;

-- Colombia is UTC-5 year-round: 05:10 UTC = 00:10 local time.
select cron.schedule(
  'kingo-cierre-mensual',
  '10 5 * * *',
  'select public.kingo_cierre_mensual_automatico();'
);
