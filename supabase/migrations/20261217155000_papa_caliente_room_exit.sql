-- Safe room exit during lobby and collision-safe room-code generation.
create or replace function public.papa_caliente_salir_sala(p_ced text,p_clave text,p_sala uuid)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.papa_caliente_salas where id=p_sala for update;
 if not found then raise exception 'La sala ya no existe'; end if;
 if s.estado<>'lobby' then raise exception 'No puedes abandonar una partida que ya comenzó'; end if;
 if s.anfitrion_cedula=p_ced then
  update public.papa_caliente_salas set estado='finalizada',finalizada_en=now() where id=p_sala;
  return jsonb_build_object('cerrada',true);
 end if;
 delete from public.papa_caliente_jugadores where sala_id=p_sala and cedula=p_ced;
 return jsonb_build_object('salida',true);
end;
$$;

create or replace function public.papa_caliente_crear_sala(p_ced text,p_clave text,p_categorias text[],p_aleatoria boolean default false)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare v_max integer; v_code text; v_id uuid; v_name text; v_cats text[];
begin
 perform public._user(p_ced,p_clave);
 select max_jugadores into v_max from public.papa_caliente_config where id=true;
 if coalesce(array_length(p_categorias,1),0)<1 then raise exception 'Selecciona al menos una categoría'; end if;
 select array_agg(clave order by clave) into v_cats from public.papa_caliente_categorias where activa and clave=any(p_categorias)
 and (creada_por is null or creada_por='ADMIN' or creada_por=p_ced);
 if coalesce(array_length(v_cats,1),0)<>coalesce(array_length(p_categorias,1),0) then raise exception 'Una o más categorías no están disponibles para tu sala'; end if;
 select nombre into v_name from public.usuarios where cedula=p_ced;
 loop
  v_code:=upper(substr(encode(gen_random_bytes(5),'hex'),1,6));
  exit when not exists(select 1 from public.papa_caliente_salas where codigo=v_code);
 end loop;
 insert into public.papa_caliente_salas(codigo,anfitrion_cedula,categorias,modo_aleatorio,max_jugadores,premios_snapshot,tiempos_snapshot)
 select v_code,p_ced,v_cats,coalesce(p_aleatoria,false),v_max,premios,tiempos_segundos from public.papa_caliente_config where id=true
 returning id into v_id;
 insert into public.papa_caliente_jugadores(sala_id,cedula,nombre,listo) values(v_id,p_ced,coalesce(v_name,p_ced),true);
 return jsonb_build_object('id',v_id,'codigo',v_code,'max_jugadores',v_max);
end;
$$;

revoke all on function public.papa_caliente_salir_sala(text,text,uuid) from public;
grant execute on function public.papa_caliente_salir_sala(text,text,uuid) to anon,authenticated;
