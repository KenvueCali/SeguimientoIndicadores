-- Publish the staged Spanish lexicon in bounded transactions to avoid PostgREST statement timeouts.
create or replace function public.papa_caliente_sync_publicar_lote(
  p_version text,
  p_despues_de text default '',
  p_limite integer default 1000
) returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $$
declare
  v_role text;
  v_publicadas integer := 0;
  v_siguiente text;
  v_total bigint := 0;
  v_hay_mas boolean := false;
begin
  v_role := coalesce(auth.jwt() ->> 'role', current_setting('request.jwt.claim.role', true));
  if v_role <> 'service_role' then
    raise exception 'No autorizado para publicar el diccionario';
  end if;
  if length(btrim(coalesce(p_version,''))) < 1 or length(p_version) > 100 then
    raise exception 'Versión de diccionario no válida';
  end if;
  if p_limite < 1 or p_limite > 2000 then
    raise exception 'El lote de publicación debe estar entre 1 y 2.000 palabras';
  end if;
  if exists (
    select 1 from public.papa_caliente_lexico_es_staging
    where version_fuente <> p_version
  ) then
    raise exception 'La versión en staging no coincide con la versión solicitada';
  end if;

  with lote as materialized (
    select palabra_normalizada, palabra, etiquetas, fuente, version_fuente
    from public.papa_caliente_lexico_es_staging
    where palabra_normalizada > coalesce(p_despues_de,'')
    order by palabra_normalizada
    limit p_limite
  )
  insert into public.papa_caliente_lexico_es(
    palabra_normalizada, palabra, etiquetas, fuente, version_fuente, actualizado_en
  )
  select palabra_normalizada, palabra, etiquetas, fuente, version_fuente, now()
  from lote
  on conflict(palabra_normalizada) do update
    set palabra = excluded.palabra,
        etiquetas = excluded.etiquetas,
        fuente = excluded.fuente,
        version_fuente = excluded.version_fuente,
        actualizado_en = excluded.actualizado_en;

  get diagnostics v_publicadas = row_count;

  select max(palabra_normalizada) into v_siguiente
  from (
    select palabra_normalizada
    from public.papa_caliente_lexico_es_staging
    where palabra_normalizada > coalesce(p_despues_de,'')
    order by palabra_normalizada
    limit p_limite
  ) lote;

  select exists (
    select 1 from public.papa_caliente_lexico_es_staging
    where palabra_normalizada > coalesce(v_siguiente, coalesce(p_despues_de,''))
  ) into v_hay_mas;

  if not v_hay_mas then
    select count(*) into v_total from public.papa_caliente_lexico_es;
    insert into public.papa_caliente_lexico_sync(
      id, fuente, version_fuente, palabras_cargadas, sincronizado_en
    )
    values(true, 'WIKCIONARIO_ES', p_version, v_total, now())
    on conflict(id) do update set
      fuente = excluded.fuente,
      version_fuente = excluded.version_fuente,
      palabras_cargadas = excluded.palabras_cargadas,
      sincronizado_en = excluded.sincronizado_en;
    truncate table public.papa_caliente_lexico_es_staging;
  end if;

  return jsonb_build_object(
    'publicadas_lote', v_publicadas,
    'siguiente_cursor', v_siguiente,
    'hay_mas', v_hay_mas,
    'palabras_locales', v_total,
    'version', p_version
  );
end;
$$;

revoke all on function public.papa_caliente_sync_publicar_lote(text,text,integer)
  from public, anon, authenticated;
grant execute on function public.papa_caliente_sync_publicar_lote(text,text,integer)
  to service_role;
