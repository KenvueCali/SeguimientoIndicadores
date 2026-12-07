-- KINGO STOP: reduce contención al guardar, permite reconectar a jugadores ya unidos
-- y añade índices para las consultas frecuentes de sala/revisión.

create index if not exists stop_jugadores_cedula_idx
  on public.stop_jugadores (cedula);
create index if not exists stop_salas_creador_cedula_idx
  on public.stop_salas (creador_cedula);
create index if not exists stop_votos_autor_categoria_idx
  on public.stop_votos (sala_id, autor_cedula, categoria);

create or replace function public.stop_buscar_codigo(p_ced text,p_clave text,p_codigo text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare s public.stop_salas%rowtype; nm text;
begin
  perform public._user(p_ced,p_clave);
  select * into s
    from public.stop_salas
   where codigo=upper(btrim(p_codigo))
     and estado <> 'finalizada';

  if s.id is null then
    raise exception 'No encontramos una sala disponible con ese código';
  end if;

  -- Una sala iniciada solo admite reconectar a quien ya estaba unido.
  if s.estado <> 'lobby' and not exists(
    select 1 from public.stop_jugadores
     where sala_id=s.id and cedula=p_ced and unido
  ) then
    raise exception 'La partida ya comenzó. Solo pueden volver a entrar los jugadores que ya estaban unidos';
  end if;

  if s.estado='lobby' then
    select nombre into nm from public.usuarios where cedula=p_ced;
    insert into public.stop_jugadores(sala_id,cedula,nombre,invitado_por)
    values(s.id,p_ced,coalesce(nm,p_ced),s.creador_cedula)
    on conflict(sala_id,cedula) do nothing;
  end if;

  return jsonb_build_object('id',s.id,'estado',s.estado);
end;
$$;

create or replace function public.stop_unirse_sala(p_ced text,p_clave text,p_sala uuid)
returns void language plpgsql security definer set search_path=public,extensions as $$
declare s public.stop_salas%rowtype; n integer; ya_unido boolean;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.stop_salas where id=p_sala for update;
  if s.id is null then raise exception 'La sala ya no está disponible'; end if;

  select j.unido into ya_unido
    from public.stop_jugadores j
   where j.sala_id=p_sala and j.cedula=p_ced;

  -- Si ya era participante, la operación es idempotente y permite reingreso
  -- incluso después de iniciar la ronda o entrar a revisión.
  if found and ya_unido then
    if s.estado='finalizada' then raise exception 'La partida ya finalizó'; end if;
    return;
  end if;

  if s.estado <> 'lobby' then
    raise exception 'La partida ya comenzó y esta cuenta no figura como participante';
  end if;

  update public.stop_jugadores
     set unido=true,unido_en=now()
   where sala_id=p_sala and cedula=p_ced;
  if not found then raise exception 'No tienes invitación para esta sala'; end if;

  select count(*) into n
    from public.stop_jugadores
   where sala_id=p_sala and unido;
  if n>s.max_jugadores then
    raise exception 'La sala alcanzó su máximo de participantes';
  end if;
end;
$$;

create or replace function public.stop_guardar_respuestas(
  p_ced text,p_clave text,p_sala uuid,p_respuestas jsonb
)
returns void language plpgsql security definer set search_path=public,extensions as $$
declare
  s public.stop_salas%rowtype;
  cat text;
  affected integer;
begin
  perform public._user(p_ced,p_clave);

  -- Lectura sin FOR UPDATE: cada participante guarda su propia fila de
  -- respuestas. Bloquear la fila de sala en cada pulsación serializaba a
  -- todos los jugadores y también retrasaba STOP y los votos.
  select * into s from public.stop_salas where id=p_sala;
  if s.id is null then raise exception 'La sala ya no está disponible'; end if;

  if not exists(
    select 1 from public.stop_jugadores
     where sala_id=p_sala and cedula=p_ced and unido
  ) then
    raise exception 'No perteneces a esta sala';
  end if;

  if s.estado <> 'jugando'
     or s.ronda_iniciada_en + make_interval(secs=>s.tiempo_limite_segundos)<=now() then
    raise exception 'Se agotó el tiempo de esta ronda';
  end if;

  if jsonb_typeof(p_respuestas) <> 'object' then
    raise exception 'Las respuestas no tienen un formato válido';
  end if;

  for cat in select jsonb_array_elements_text(s.categorias) loop
    if not (p_respuestas ? cat) then
      raise exception 'Falta el campo %',cat;
    end if;
  end loop;

  -- La condición se vuelve a comprobar al escribir para no aceptar respuestas
  -- después de que STOP o el vencimiento hayan cerrado la ronda.
  insert into public.stop_respuestas(sala_id,cedula,respuestas,guardada_en)
  select p_sala,p_ced,p_respuestas,now()
   where exists(
     select 1 from public.stop_salas s2
      where s2.id=p_sala
        and s2.estado='jugando'
        and s2.ronda_iniciada_en + make_interval(secs=>s2.tiempo_limite_segundos)>now()
   )
  on conflict(sala_id,cedula) do update
    set respuestas=excluded.respuestas,guardada_en=now()
    where exists(
      select 1 from public.stop_salas s2
       where s2.id=p_sala
         and s2.estado='jugando'
         and s2.ronda_iniciada_en + make_interval(secs=>s2.tiempo_limite_segundos)>now()
    );

  get diagnostics affected = row_count;
  if affected=0 then
    raise exception 'La ronda terminó antes de guardar las respuestas';
  end if;
end;
$$;

revoke all on function public.stop_buscar_codigo(text,text,text) from public;
grant execute on function public.stop_buscar_codigo(text,text,text) to anon,authenticated;
revoke all on function public.stop_unirse_sala(text,text,uuid) from public;
grant execute on function public.stop_unirse_sala(text,text,uuid) to anon,authenticated;
revoke all on function public.stop_guardar_respuestas(text,text,uuid,jsonb) from public;
grant execute on function public.stop_guardar_respuestas(text,text,uuid,jsonb) to anon,authenticated;
