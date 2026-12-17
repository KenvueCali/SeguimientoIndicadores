-- Papa Caliente: administración de categorías y escritura estable durante la sincronización.
create or replace function public.papa_caliente_admin_categoria_actualizar(
  p_admin text,p_clave text,p_nombre text,p_palabras text[] default null
)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare v_tipo text; v_count integer:=0; w text;
begin
  perform public._admin(p_admin);
  if length(btrim(coalesce(p_nombre,'')))<2 or length(p_nombre)>50 then raise exception 'Nombre de categoría no válido'; end if;
  select tipo into v_tipo from public.papa_caliente_categorias where clave=p_clave for update;
  if not found then raise exception 'La categoría no existe'; end if;
  update public.papa_caliente_categorias set nombre=btrim(p_nombre) where clave=p_clave;
  if p_palabras is not null then
    if coalesce(array_length(p_palabras,1),0)<1 or array_length(p_palabras,1)>2000 then
      raise exception 'Para reemplazar el banco, agrega entre 1 y 2.000 palabras';
    end if;
    delete from public.papa_caliente_diccionario where categoria=p_clave and fuente='ADMIN';
    foreach w in array p_palabras loop
      if length(btrim(w)) between 2 and 50 then
        insert into public.papa_caliente_diccionario(categoria,palabra,palabra_normalizada,creada_por,fuente)
        values(p_clave,btrim(w),public.papa_caliente__normaliza(w),'ADMIN','ADMIN')
        on conflict(categoria,palabra_normalizada) do nothing;
        v_count:=v_count+1;
      end if;
    end loop;
    if v_count=0 then raise exception 'No se encontraron palabras válidas'; end if;
  else
    select count(*) into v_count from public.papa_caliente_diccionario where categoria=p_clave;
  end if;
  return jsonb_build_object('actualizada',true,'clave',p_clave,'tipo',v_tipo,'palabras',v_count);
end;
$$;

create or replace function public.papa_caliente_admin_categoria_estado(p_admin text,p_clave text,p_activa boolean)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare v_count integer;
begin
  perform public._admin(p_admin);
  update public.papa_caliente_categorias set activa=coalesce(p_activa,false) where clave=p_clave;
  get diagnostics v_count=row_count;
  if v_count=0 then raise exception 'La categoría no existe'; end if;
  return jsonb_build_object('actualizada',true,'clave',p_clave,'activa',p_activa);
end;
$$;

revoke all on function public.papa_caliente_admin_categoria_actualizar(text,text,text,text[]) from public;
revoke all on function public.papa_caliente_admin_categoria_estado(text,text,boolean) from public;
grant execute on function public.papa_caliente_admin_categoria_actualizar(text,text,text,text[]) to anon,authenticated;
grant execute on function public.papa_caliente_admin_categoria_estado(text,text,boolean) to anon,authenticated;
