-- Corrige colisiones de orden al editar niveles de Flappy Bird Kenvue.
-- Conserva los UUID y el progreso de los jugadores; cuando se ocupa un orden,
-- intercambia las posiciones dentro del mismo mundo o reubica el nivel desplazado
-- en la primera posición libre si se cambia de mundo.

create or replace function public.sala_juegos_admin_nivel_mundo_guardar(
 p_admin text,p_id uuid,p_mundo_id uuid,p_nombre text,p_orden integer,p_objetivo integer,
 p_dificultad text default 'media',p_velocidad numeric default 1,p_espacio integer default 154,p_activa boolean default true
) returns uuid language plpgsql security definer set search_path to public,extensions as $function$
declare
 v_id uuid;
 v_old_world uuid;
 v_old_order integer;
 v_conflict_id uuid;
 v_temp_order integer;
begin
 perform public._admin(p_admin);
 if not exists(select 1 from public.sala_juegos_mundos where id=p_mundo_id) then raise exception 'Selecciona un mundo válido'; end if;
 if length(trim(coalesce(p_nombre,'')))<2 or length(trim(p_nombre))>60 then raise exception 'El nombre del nivel debe tener entre 2 y 60 caracteres'; end if;
 if p_orden is null or p_orden<1 or p_orden>100 then raise exception 'Orden de nivel no válido'; end if;
 if p_objetivo is null or p_objetivo<1 or p_objetivo>500 then raise exception 'El récord objetivo debe estar entre 1 y 500'; end if;
 if p_dificultad not in ('facil','media','dificil') then raise exception 'Dificultad no válida'; end if;
 if p_velocidad<0.7 or p_velocidad>2.5 then raise exception 'Velocidad no válida'; end if;
 if p_espacio<90 or p_espacio>220 then raise exception 'Separación de obstáculos no válida'; end if;

 -- Serializa las modificaciones del mismo mundo para evitar carreras al reservar un orden.
 perform pg_advisory_xact_lock(hashtext(p_mundo_id::text));

 if p_id is null then
  insert into public.sala_juegos_etapas(mundo_id,nombre,orden,puntaje_objetivo,dificultad,velocidad,espacio_obstaculos,activa)
  values(p_mundo_id,trim(p_nombre),p_orden,p_objetivo,p_dificultad,p_velocidad,p_espacio,coalesce(p_activa,true))
  returning id into v_id;
 else
  select mundo_id,orden into v_old_world,v_old_order
  from public.sala_juegos_etapas where id=p_id for update;
  if not found then raise exception 'No se encontró el nivel'; end if;

  select id into v_conflict_id
  from public.sala_juegos_etapas
  where mundo_id=p_mundo_id and orden=p_orden and id<>p_id
  for update;

  if v_conflict_id is not null then
   if v_old_world=p_mundo_id then
    -- Libera el orden destino y realiza un intercambio sin violar la clave única.
    select coalesce(max(orden),0)+1 into v_temp_order
    from public.sala_juegos_etapas where mundo_id=p_mundo_id;
    update public.sala_juegos_etapas set orden=v_temp_order,actualizado_en=now()
    where id=p_id;
    update public.sala_juegos_etapas set orden=v_old_order,actualizado_en=now()
    where id=v_conflict_id;
   else
    -- Si el nivel cambia de mundo, reubica el nivel que ocupa el orden solicitado.
    select candidate into v_temp_order
    from generate_series(1,100) candidate
    where not exists(
      select 1 from public.sala_juegos_etapas e
      where e.mundo_id=p_mundo_id and e.orden=candidate
    )
    order by candidate
    limit 1;
    if v_temp_order is null then
     raise exception 'El mundo seleccionado ya tiene 100 niveles y no dispone de un orden libre';
    end if;
    update public.sala_juegos_etapas set orden=v_temp_order,actualizado_en=now()
    where id=v_conflict_id;
   end if;
  end if;

  update public.sala_juegos_etapas set mundo_id=p_mundo_id,nombre=trim(p_nombre),orden=p_orden,
   puntaje_objetivo=p_objetivo,dificultad=p_dificultad,velocidad=p_velocidad,
   espacio_obstaculos=p_espacio,activa=coalesce(p_activa,true),actualizado_en=now()
  where id=p_id returning id into v_id;
 end if;
 return v_id;
end;$function$;

revoke all on function public.sala_juegos_admin_nivel_mundo_guardar(text,uuid,uuid,text,integer,integer,text,numeric,integer,boolean) from public;
grant execute on function public.sala_juegos_admin_nivel_mundo_guardar(text,uuid,uuid,text,integer,integer,text,numeric,integer,boolean) to anon,authenticated;

notify pgrst,'reload schema';
