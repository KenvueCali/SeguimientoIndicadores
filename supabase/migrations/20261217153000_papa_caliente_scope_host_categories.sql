-- Scope host-created dictionaries to their owner; a room shares its category key with invited players.
create or replace function public.papa_caliente_categorias(p_ced text,p_clave text)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
begin
 perform public._user(p_ced,p_clave);
 return coalesce((select jsonb_agg(jsonb_build_object('clave',c.clave,'nombre',c.nombre,'tipo',c.tipo) order by c.nombre)
  from public.papa_caliente_categorias c
  where c.activa and (c.creada_por is null or c.creada_por='ADMIN' or c.creada_por=p_ced)),'[]'::jsonb);
end;
$$;

create or replace function public.papa_caliente_categoria_crear(p_ced text,p_clave text,p_sala uuid,p_nombre text,p_palabras text[])
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare k text:='u'||public.papa_caliente__normaliza(p_ced)||'_'||public.papa_caliente__normaliza(p_nombre); w text; n integer:=0;
begin
 perform public._user(p_ced,p_clave);
 if length(btrim(coalesce(p_nombre,'')))<2 or length(p_nombre)>50 then raise exception 'Nombre de categoría no válido'; end if;
 if coalesce(array_length(p_palabras,1),0)<1 or array_length(p_palabras,1)>500 then raise exception 'Agrega entre 1 y 500 palabras'; end if;
 if not exists(select 1 from public.papa_caliente_salas where id=p_sala and anfitrion_cedula=p_ced and estado='lobby') then raise exception 'Solo el anfitrión puede crear categorías antes de iniciar'; end if;
 insert into public.papa_caliente_categorias(clave,nombre,tipo,creada_por) values(k,btrim(p_nombre),'personalizada',p_ced)
 on conflict(clave) do update set nombre=excluded.nombre,activa=true;
 foreach w in array p_palabras loop
  if length(btrim(w)) between 2 and 50 then
   insert into public.papa_caliente_diccionario(categoria,palabra,palabra_normalizada,creada_por)
   values(k,btrim(w),public.papa_caliente__normaliza(w),p_ced)
   on conflict(categoria,palabra_normalizada) do nothing;
   n:=n+1;
  end if;
 end loop;
 update public.papa_caliente_salas set categorias=array_append(categorias,k) where id=p_sala and not k=any(categorias);
 return jsonb_build_object('clave',k,'palabras_procesadas',n);
end;
$$;
