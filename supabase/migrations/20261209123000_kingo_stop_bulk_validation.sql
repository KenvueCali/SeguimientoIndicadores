create or replace function public.stop_votar_lote(
  p_ced text,
  p_clave text,
  p_sala uuid,
  p_votos jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $function$
declare
  s public.stop_salas%rowtype;
  item jsonb;
  v_autor text;
  v_categoria text;
  v_valida boolean;
  result jsonb;
begin
  perform public._user(p_ced,p_clave);
  select * into s
  from public.stop_salas
  where id=p_sala
  for no key update;

  if not found or s.estado<>'revision' then
    raise exception 'La revisión ya terminó';
  end if;
  if not exists(
    select 1 from public.stop_jugadores
    where sala_id=p_sala and cedula=p_ced and unido
  ) then
    raise exception 'No perteneces a esta sala';
  end if;
  if jsonb_typeof(p_votos)<>'array' or jsonb_array_length(p_votos)=0 then
    raise exception 'No hay respuestas pendientes para validar';
  end if;
  if jsonb_array_length(p_votos)>1000 then
    raise exception 'El lote supera el máximo permitido';
  end if;

  for item in select value from jsonb_array_elements(p_votos)
  loop
    v_autor:=nullif(item->>'autor','');
    v_categoria:=nullif(item->>'categoria','');
    if v_autor is null or v_categoria is null or jsonb_typeof(item->'valida')<>'boolean' then
      raise exception 'El lote contiene una validación incompleta';
    end if;
    v_valida:=(item->>'valida')::boolean;
    if v_autor=p_ced then
      raise exception 'No puedes revisar tu propia respuesta';
    end if;
    if not exists(
      select 1 from public.stop_respuestas r
      join public.stop_jugadores j on j.sala_id=r.sala_id and j.cedula=r.cedula and j.unido
      where r.sala_id=p_sala and r.cedula=v_autor
        and length(btrim(coalesce(r.respuestas->>v_categoria,'')))>0
    ) then
      raise exception 'Una de las respuestas seleccionadas ya no existe';
    end if;
    insert into public.stop_votos(sala_id,revisor_cedula,autor_cedula,categoria,valida)
    values(p_sala,p_ced,v_autor,v_categoria,v_valida)
    on conflict(sala_id,revisor_cedula,autor_cedula,categoria) do nothing;
  end loop;

  result:=public.stop_votar(p_ced,p_clave,p_sala,null,null,null);
  return result;
end;
$function$;

revoke all on function public.stop_votar_lote(text,text,uuid,jsonb) from public;
grant execute on function public.stop_votar_lote(text,text,uuid,jsonb) to anon, authenticated;
