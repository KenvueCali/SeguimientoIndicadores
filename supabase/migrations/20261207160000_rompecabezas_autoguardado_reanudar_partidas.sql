alter table public.rompecabezas_intentos
  add column if not exists solucion integer[],
  add column if not exists guardado_en timestamptz;

create or replace function public.rompecabezas_iniciar(p_ced text,p_clave text,p_nivel_id uuid)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_level public.rompecabezas_niveles%rowtype; v_image public.rompecabezas_imagenes%rowtype; v_attempt public.rompecabezas_intentos%rowtype; v_resumed boolean:=false;
begin
 perform public._user(p_ced,p_clave);
 if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en la Sala de juegos'; end if;
 select * into v_level from public.rompecabezas_niveles where id=p_nivel_id and activa;
 if v_level.id is null then raise exception 'Este nivel no está disponible'; end if;
 select * into v_attempt from public.rompecabezas_intentos
 where cedula=p_ced and nivel_id=p_nivel_id and finalizada_en is null and iniciada_en > now()-interval '4 hours'
 order by iniciada_en desc limit 1 for update;
 if v_attempt.id is not null then
   select * into v_image from public.rompecabezas_imagenes where id=v_attempt.imagen_id and activa;
   if v_image.id is not null then v_resumed:=true;
   else update public.rompecabezas_intentos set finalizada_en=now() where id=v_attempt.id; v_attempt.id:=null; end if;
 end if;
 if v_attempt.id is null then
   select * into v_image from public.rompecabezas_imagenes where nivel_id=p_nivel_id and activa order by random() limit 1;
   if v_image.id is null then raise exception 'Este nivel todavía no tiene imágenes disponibles'; end if;
   insert into public.rompecabezas_intentos(cedula,nivel_id,imagen_id,piezas,puntos_configurados,solucion,guardado_en)
   values(p_ced,p_nivel_id,v_image.id,v_level.piezas,v_level.puntos,array_fill(-1,array[v_level.piezas]),now()) returning * into v_attempt;
 end if;
 return jsonb_build_object('attempt_id',v_attempt.id,'level_id',v_level.id,'level_name',v_level.nombre,
  'image_id',v_image.id,'image_name',v_image.nombre,'image_data',v_image.imagen_data,
  'pieces',v_attempt.piezas,'points',v_attempt.puntos_configurados,'started_at',v_attempt.iniciada_en,
  'solution',coalesce(v_attempt.solucion,array_fill(-1,array[v_attempt.piezas])),'resumed',v_resumed,'saved_at',v_attempt.guardado_en);
end; $$;

create or replace function public.rompecabezas_guardar_progreso(p_ced text,p_clave text,p_intento uuid,p_solucion integer[])
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_attempt public.rompecabezas_intentos%rowtype; v_len integer;
begin
 perform public._user(p_ced,p_clave);
 select * into v_attempt from public.rompecabezas_intentos where id=p_intento and cedula=p_ced
   and finalizada_en is null and iniciada_en > now()-interval '4 hours' for update;
 if v_attempt.id is null then raise exception 'La partida ya no está disponible para guardar. Vuelve a iniciar el nivel'; end if;
 v_len:=coalesce(array_length(p_solucion,1),0);
 if v_len<>v_attempt.piezas or exists(select 1 from unnest(p_solucion) as x(v) where x.v < -1 or x.v >= v_attempt.piezas)
   or (select count(distinct x.v) from unnest(p_solucion) as x(v) where x.v>=0) <> (select count(x.v) from unnest(p_solucion) as x(v) where x.v>=0)
 then raise exception 'El progreso enviado no es válido'; end if;
 update public.rompecabezas_intentos set solucion=p_solucion,guardado_en=now() where id=p_intento;
 return jsonb_build_object('saved',true,'saved_at',now());
end; $$;
revoke all on function public.rompecabezas_guardar_progreso(text,text,uuid,integer[]) from public;
grant execute on function public.rompecabezas_guardar_progreso(text,text,uuid,integer[]) to anon,authenticated;
