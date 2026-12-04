alter table public.sala_juegos_bonos_finalizacion drop constraint if exists sala_juegos_bonos_finalizacion_puntos_check;
insert into public.configuracion_ranking(clave,valor_int,actualizado)
values('puntos_bono_finalizacion_flappy',500,now())
on conflict(clave) do nothing;

create or replace function public.sala_juegos_admin_estado(p_admin text)
returns jsonb language plpgsql security definer set search_path to public,extensions
as $function$
declare v_points integer; v_bonus integer;
begin
 perform public._admin(p_admin);
 select coalesce(valor_int,2) into v_points from public.configuracion_ranking where clave='puntos_nuevo_record_flappy';
 select coalesce(valor_int,500) into v_bonus from public.configuracion_ranking where clave='puntos_bono_finalizacion_flappy';
 return jsonb_build_object(
  'points_per_record',coalesce(v_points,2),
  'completion_bonus_points',coalesce(v_bonus,500),
  'levels',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',nombre,'score',puntaje_requerido,'active',activa) order by puntaje_requerido) from public.sala_juegos_niveles),'[]'::jsonb),
  'birds',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',nombre,'image',imagen_data,'active',activa,'unlock_score',puntaje_desbloqueo) order by creada_en desc) from public.sala_juegos_aves),'[]'::jsonb),
  'pipes',(select jsonb_build_object('top',imagen_superior,'bottom',imagen_inferior) from public.sala_juegos_tubos where id=true),
  'records',coalesce((select jsonb_agg(jsonb_build_object('cedula',r.cedula,'nombre',u.nombre,'record',r.mejor_puntaje,'points',r.puntos_acumulados,'sessions',r.partidas) order by r.mejor_puntaje desc) from public.sala_juegos_records r join public.usuarios u using(cedula)),'[]'::jsonb)
 );
end;
$function$;

create or replace function public.sala_juegos_admin_set_bono_finalizacion(p_admin text,p_puntos integer)
returns void language plpgsql security definer set search_path to public,extensions
as $function$
begin
 perform public._admin(p_admin);
 if p_puntos is null or p_puntos<0 or p_puntos>100000 then
   raise exception 'El bono debe estar entre 0 y 100000 puntos';
 end if;
 insert into public.configuracion_ranking(clave,valor_int,actualizado)
 values('puntos_bono_finalizacion_flappy',p_puntos,now())
 on conflict(clave) do update set valor_int=excluded.valor_int,actualizado=now();
end;
$function$;

create or replace function public._sala_juegos_registrar_nivel_completado()
returns trigger language plpgsql security definer set search_path=''
as $function$
declare
 v_world uuid; v_next uuid; v_bonus_cedula text; v_bonus_points integer;
begin
 if new.finalizada_en is null or new.puntaje is null or new.nivel_id is null or new.es_repeticion then return new; end if;
 select e.mundo_id into v_world from public.sala_juegos_etapas e
 join public.sala_juegos_mundos m on m.id=e.mundo_id
 where e.id=new.nivel_id and e.activa and m.activa and new.puntaje>=e.puntaje_objetivo;
 if v_world is null then return new; end if;

 insert into public.sala_juegos_progreso_niveles(cedula,nivel_id,mejor_puntaje,partida_id)
 values(new.cedula,new.nivel_id,new.puntaje,new.id)
 on conflict(cedula,nivel_id) do update
 set mejor_puntaje=greatest(public.sala_juegos_progreso_niveles.mejor_puntaje,excluded.mejor_puntaje);

 if not exists(select 1 from public.sala_juegos_etapas e where e.mundo_id=v_world and e.activa
   and not exists(select 1 from public.sala_juegos_progreso_niveles p where p.cedula=new.cedula and p.nivel_id=e.id)) then
   insert into public.sala_juegos_progreso_mundos(cedula,mundo_id,completado_en)
   values(new.cedula,v_world,now())
   on conflict(cedula,mundo_id) do update set completado_en=coalesce(public.sala_juegos_progreso_mundos.completado_en,excluded.completado_en);
   select m.id into v_next from public.sala_juegos_mundos m
   where m.activa and m.orden>(select orden from public.sala_juegos_mundos where id=v_world)
   order by m.orden limit 1;
   if v_next is not null then
     insert into public.sala_juegos_progreso_mundos(cedula,mundo_id) values(new.cedula,v_next)
     on conflict(cedula,mundo_id) do nothing;
   end if;
 end if;

 if exists(select 1 from public.sala_juegos_etapas e join public.sala_juegos_mundos m on m.id=e.mundo_id where e.activa and m.activa)
 and not exists(
   select 1 from public.sala_juegos_etapas e join public.sala_juegos_mundos m on m.id=e.mundo_id
   where e.activa and m.activa and not exists(
     select 1 from public.sala_juegos_progreso_niveles p where p.cedula=new.cedula and p.nivel_id=e.id
   )
 ) then
   select coalesce(valor_int,500) into v_bonus_points from public.configuracion_ranking where clave='puntos_bono_finalizacion_flappy';
   v_bonus_points:=greatest(0,coalesce(v_bonus_points,500));
   insert into public.sala_juegos_bonos_finalizacion(cedula,partida_id,puntos)
   values(new.cedula,new.id,v_bonus_points)
   on conflict(cedula) do nothing
   returning cedula into v_bonus_cedula;
   if v_bonus_cedula is not null and v_bonus_points>0 then
     update public.sala_juegos_records
     set puntos_acumulados=coalesce(puntos_acumulados,0)+v_bonus_points,actualizado_en=now()
     where cedula=new.cedula;
     update public.sala_juegos_partidas
     set puntos_otorgados=coalesce(puntos_otorgados,0)+v_bonus_points
     where id=new.id;
   end if;
 end if;
 return new;
end;
$function$;

grant execute on function public.sala_juegos_admin_set_bono_finalizacion(text,integer) to anon,authenticated;
revoke all on function public.sala_juegos_admin_set_bono_finalizacion(text,integer) from public;
notify pgrst,'reload schema';
