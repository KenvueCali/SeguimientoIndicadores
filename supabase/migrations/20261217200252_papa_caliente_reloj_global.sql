-- Papa Caliente: reloj compartido por ronda y ajustes visibles.
-- Cada ronda usa un único vencimiento en papa_caliente_salas.turno_vence_en.
alter table public.papa_caliente_salas
  add column if not exists reloj_evento_id bigint not null default 0,
  add column if not exists reloj_ajuste_segundos integer not null default 0,
  add column if not exists reloj_evento_en timestamptz;

create or replace function public.papa_caliente__ajustar_reloj_respuesta()
returns trigger
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare v_deadline timestamptz;
begin
  if new.estado='respondido' and old.estado is distinct from new.estado then
    update public.papa_caliente_salas
    set turno_vence_en=turno_vence_en-interval '1 second',
        reloj_evento_id=reloj_evento_id+1,
        reloj_ajuste_segundos=-1,
        reloj_evento_en=clock_timestamp()
    where id=new.sala_id and estado='jugando'
    returning turno_vence_en into v_deadline;
    if v_deadline is not null then
      update public.papa_caliente_turnos set vence_en=v_deadline where id=new.id;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists papa_caliente_reloj_respuesta_trg on public.papa_caliente_turnos;
create trigger papa_caliente_reloj_respuesta_trg
after update of estado on public.papa_caliente_turnos
for each row execute function public.papa_caliente__ajustar_reloj_respuesta();

create or replace function public.papa_caliente__ajustar_reloj_eliminacion()
returns trigger
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare v_deadline timestamptz; v_turn bigint;
begin
  if old.estado='activo' and new.estado='eliminado' then
    update public.papa_caliente_salas
    set turno_vence_en=turno_vence_en-interval '2 seconds',
        reloj_evento_id=reloj_evento_id+1,
        reloj_ajuste_segundos=-2,
        reloj_evento_en=clock_timestamp()
    where id=new.sala_id and estado='jugando'
    returning turno_vence_en,turno_actual_id into v_deadline,v_turn;
    if v_deadline is not null and v_turn is not null then
      update public.papa_caliente_turnos set vence_en=v_deadline where id=v_turn;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists papa_caliente_reloj_eliminacion_trg on public.papa_caliente_jugadores;
create trigger papa_caliente_reloj_eliminacion_trg
after update of estado on public.papa_caliente_jugadores
for each row execute function public.papa_caliente__ajustar_reloj_eliminacion();


create or replace function public.papa_caliente__avanzar(p_sala uuid,p_destino text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare
  s public.papa_caliente_salas%rowtype;
  v_next text;
  v_round integer;
  v_sec integer;
  v_letter text;
  v_cat text;
  v_turn_id bigint;
  v_active integer;
  v_now timestamptz;
  v_deadline timestamptz;
  v_new_round boolean:=false;
begin
  v_now:=clock_timestamp();
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or s.estado <> 'jugando' then
    return jsonb_build_object('estado','no_activa');
  end if;

  select count(*) into v_active
  from public.papa_caliente_jugadores
  where sala_id=p_sala and estado='activo';

  if v_active <= 1 then
    perform public.papa_caliente__finalizar(p_sala);
    return jsonb_build_object('finalizada',true,'motivo','un_solo_jugador');
  end if;

  -- El reloj pertenece a toda la ronda. Si se agotó, nadie más juega esa ronda.
  if s.turno_vence_en is null or s.turno_vence_en<=v_now then
    v_new_round:=true;
  else
    select j.cedula into v_next
    from public.papa_caliente_jugadores j
    where j.sala_id=p_sala and j.estado='activo'
      and (p_destino is null or j.cedula=p_destino)
      and not exists (
        select 1 from public.papa_caliente_turnos t
        where t.sala_id=p_sala and t.ronda=s.ronda and t.jugador_cedula=j.cedula
      )
    order by random()
    limit 1;
    if v_next is null then v_new_round:=true; end if;
  end if;

  if v_new_round then
    if s.ronda>=s.rondas_maximas then
      perform public.papa_caliente__finalizar(p_sala);
      return jsonb_build_object('finalizada',true,'motivo','rondas_completadas');
    end if;
    v_round:=s.ronda+1;
    v_sec:=coalesce(s.tiempos_snapshot[least(v_round,array_length(s.tiempos_snapshot,1))],5);
    v_deadline:=v_now+make_interval(secs=>v_sec);
    select j.cedula into v_next
    from public.papa_caliente_jugadores j
    where j.sala_id=p_sala and j.estado='activo'
    order by random()
    limit 1;
  else
    v_round:=s.ronda;
    v_deadline:=s.turno_vence_en;
    v_sec:=greatest(1,ceil(extract(epoch from (v_deadline-v_now)))::integer);
  end if;

  if v_next is null then
    perform public.papa_caliente__finalizar(p_sala);
    return jsonb_build_object('finalizada',true);
  end if;

  v_letter:=substr('ABCDEFGHIJKLMNÑOPQRSTUVWXYZ',1+floor(random()*27)::integer,1);
  v_cat:=case when s.modo_aleatorio
    then s.categorias[1+floor(random()*array_length(s.categorias,1))::integer]
    else s.categorias[1+((v_round-1)%array_length(s.categorias,1))]
  end;

  insert into public.papa_caliente_turnos(
    sala_id,ronda,jugador_cedula,categoria,letra,segundos,inicia_en,vence_en
  ) values (
    p_sala,v_round,v_next,v_cat,v_letter,v_sec,v_now,v_deadline
  ) returning id into v_turn_id;

  update public.papa_caliente_salas
  set ronda=v_round,jugador_actual=v_next,turno_actual_id=v_turn_id,
      letra=v_letter,turno_inicia_en=v_now,turno_vence_en=v_deadline,
      tiempo_actual=case when v_new_round then v_sec else s.tiempo_actual end
  where id=p_sala;

  return jsonb_build_object(
    'ronda',v_round,'jugador_actual',v_next,'letra',v_letter,
    'categoria',v_cat,'segundos',v_sec,'turno_id',v_turn_id,
    'reloj_global',true,'nueva_ronda',v_new_round
  );
end;
$$;

create or replace function public.papa_caliente_estado(p_ced text,p_clave text,p_sala uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; t public.papa_caliente_turnos%rowtype;
  v_active integer:=0; v_eligible integer:=0; v_required integer:=2;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or not exists(select 1 from public.papa_caliente_jugadores where sala_id=p_sala and cedula=p_ced) then
    raise exception 'No tienes acceso a esta sala';
  end if;
  if s.estado='jugando' then
    select * into t from public.papa_caliente_turnos where id=s.turno_actual_id for update;
    if found and t.estado in ('activo','respondido') and clock_timestamp()>=t.vence_en then
      update public.papa_caliente_jugadores set estado='eliminado',eliminado_en=clock_timestamp()
      where sala_id=p_sala and cedula=t.jugador_cedula and estado='activo';
      update public.papa_caliente_turnos set estado='expirado' where id=t.id;
      perform public.papa_caliente__avanzar(p_sala);
      select * into s from public.papa_caliente_salas where id=p_sala;
      select * into t from public.papa_caliente_turnos where id=s.turno_actual_id;
    end if;
  end if;
  select count(*) into v_active from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo';
  v_eligible:=greatest(0,v_active-1);
  v_required:=greatest(2,(v_eligible/2)+1);
  return jsonb_build_object(
    'sala',jsonb_build_object('id',s.id,'codigo',s.codigo,'estado',s.estado,'anfitrion',s.anfitrion_cedula,
      'max_jugadores',s.max_jugadores,'ronda',s.ronda,'rondas_maximas',s.rondas_maximas,
      'jugador_actual',s.jugador_actual,'letra',s.letra,'vence_en',s.turno_vence_en,
      'tiempo_actual',s.tiempo_actual,'reloj_evento_id',s.reloj_evento_id,'reloj_ajuste_segundos',s.reloj_ajuste_segundos,'reloj_evento_en',s.reloj_evento_en,'reloj_servidor_en',clock_timestamp(),'categoria',coalesce((select nombre from public.papa_caliente_categorias where clave=t.categoria),t.categoria),
      'turno_estado',t.estado,'turno_id',t.id),
    'jugadores',(select coalesce(jsonb_agg(jsonb_build_object('cedula',j.cedula,'nombre',j.nombre,'estado',j.estado,
      'posicion',j.posicion,'listo',j.listo,'avatar_id',coalesce(u.avatar_id,'avatar_01'),
      'puntos',j.puntos_acumulados,
      'participo_ronda',(s.estado='jugando' and exists(select 1 from public.papa_caliente_turnos x
        where x.sala_id=p_sala and x.ronda=s.ronda and x.jugador_cedula=j.cedula)))
      order by case when j.estado='activo' then 0 else 1 end,j.unido_en),'[]'::jsonb)
      from public.papa_caliente_jugadores j left join public.usuarios u on u.cedula=j.cedula where j.sala_id=p_sala),
    'resultados',(select coalesce(jsonb_agg(jsonb_build_object('nombre',r.nombre,'posicion',r.posicion,
      'puntos',r.puntos,'puntuacion',r.puntuacion) order by r.posicion),'[]'::jsonb)
      from public.papa_caliente_resultados r where r.sala_id=p_sala),
    'mi_turno',(s.jugador_actual=p_ced),
    'respuesta_aceptada',(t.jugador_cedula=p_ced and t.estado='respondido'),
    'puntos_ultima_respuesta',case when t.jugador_cedula=p_ced then t.puntos_obtenidos else null end,
    'palabra_actual',case when t.estado='respondido' then jsonb_build_object(
      'palabra',t.palabra,'cedula',t.jugador_cedula,
      'nombre',(select nombre from public.papa_caliente_jugadores where sala_id=p_sala and cedula=t.jugador_cedula),
      'votos',(select count(*) from public.papa_caliente_votos_palabra where turno_id=t.id),
      'votos_requeridos',v_required,
      'mi_voto',exists(select 1 from public.papa_caliente_votos_palabra where turno_id=t.id and votante_cedula=p_ced),
      'puede_votar',(s.estado='jugando' and s.jugador_actual<>p_ced and v_active>=3 and clock_timestamp()<t.vence_en)
    ) else null end
  );
end;
$$;

revoke all on function public.papa_caliente__ajustar_reloj_respuesta() from public, anon, authenticated;
revoke all on function public.papa_caliente__ajustar_reloj_eliminacion() from public, anon, authenticated;
