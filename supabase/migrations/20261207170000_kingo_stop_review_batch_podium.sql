-- STOP: validación por lote y podio final desde resultados acumulados.
-- La función conserva la validación y el cálculo de puntos existentes; agrupa
-- todas las decisiones de un turno en una sola llamada HTTP/transacción.
create or replace function public.stop_votar_lote(
  p_ced text, p_clave text, p_sala uuid, p_votos jsonb
) returns jsonb
language plpgsql security definer set search_path=public,extensions
as $$
declare v jsonb; resultado jsonb := '{}'::jsonb; total integer := 0;
begin
  perform public._user(p_ced,p_clave);
  if jsonb_typeof(coalesce(p_votos,'[]'::jsonb)) <> 'array' then
    raise exception 'El lote de validaciones debe ser una lista';
  end if;
  if jsonb_array_length(coalesce(p_votos,'[]'::jsonb)) < 1
     or jsonb_array_length(coalesce(p_votos,'[]'::jsonb)) > 100 then
    raise exception 'Envía entre 1 y 100 validaciones por lote';
  end if;
  for v in select value from jsonb_array_elements(p_votos) loop
    if nullif(v->>'autor','') is null or nullif(v->>'categoria','') is null
       or lower(coalesce(v->>'valida','')) not in ('true','false') then
      raise exception 'Una validación del lote está incompleta';
    end if;
    resultado := public.stop_votar(
      p_ced,p_clave,p_sala,v->>'autor',v->>'categoria',(v->>'valida')::boolean
    );
    total := total + 1;
  end loop;
  return coalesce(resultado,'{}'::jsonb) || jsonb_build_object('batch_count',total);
end;
$$;
revoke all on function public.stop_votar_lote(text,text,uuid,jsonb) from public;
grant execute on function public.stop_votar_lote(text,text,uuid,jsonb) to anon,authenticated;
