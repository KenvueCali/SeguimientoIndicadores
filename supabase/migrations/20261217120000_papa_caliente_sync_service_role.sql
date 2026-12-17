-- Allow GitHub Actions to publish the local Wiktionary cache using a dedicated
-- service_role-only RPC. The KINGO administrator password is never stored in CI.
create or replace function public.papa_caliente_sync_importar_lexico(
  p_items jsonb,
  p_version text,
  p_final boolean default false
) returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $$
declare
  v_batch integer := 0;
  v_total bigint := 0;
  v_role text;
begin
  v_role := coalesce(
    auth.jwt() ->> 'role',
    current_setting('request.jwt.claim.role', true)
  );
  if v_role <> 'service_role' then
    raise exception 'No autorizado para sincronizar el diccionario';
  end if;

  if p_items is null or jsonb_typeof(p_items) <> 'array'
     or jsonb_array_length(p_items) > 5000 then
    raise exception 'La importación debe ser un arreglo de máximo 5.000 palabras por lote';
  end if;
  if length(btrim(coalesce(p_version,''))) < 1 or length(p_version) > 100 then
    raise exception 'Versión de diccionario no válida';
  end if;

  if exists (
    select 1 from public.papa_caliente_lexico_es_staging
    where version_fuente <> p_version
  ) then
    truncate table public.papa_caliente_lexico_es_staging;
  end if;

  insert into public.papa_caliente_lexico_es_staging(
    palabra_normalizada, palabra, etiquetas, fuente, version_fuente, actualizado_en
  )
  select
    public.papa_caliente__normaliza(x->>'palabra'),
    btrim(x->>'palabra'),
    coalesce(array(
      select lower(btrim(tag.value))
      from jsonb_array_elements_text(coalesce(x->'etiquetas','[]'::jsonb)) as tag(value)
    ), array[]::text[]),
    'WIKCIONARIO_ES',
    p_version,
    now()
  from jsonb_array_elements(p_items) x
  where length(btrim(coalesce(x->>'palabra',''))) between 2 and 50
    and public.papa_caliente__normaliza(x->>'palabra') <> ''
  on conflict(palabra_normalizada) do update
    set palabra = excluded.palabra,
        etiquetas = array(
          select distinct unnest(
            public.papa_caliente_lexico_es_staging.etiquetas || excluded.etiquetas
          )
        ),
        version_fuente = excluded.version_fuente,
        actualizado_en = now();

  get diagnostics v_batch = row_count;

  if p_final then
    insert into public.papa_caliente_lexico_es(
      palabra_normalizada, palabra, etiquetas, fuente, version_fuente, actualizado_en
    )
    select palabra_normalizada, palabra, etiquetas, fuente, version_fuente, now()
    from public.papa_caliente_lexico_es_staging
    on conflict(palabra_normalizada) do update
      set palabra = excluded.palabra,
          etiquetas = excluded.etiquetas,
          fuente = excluded.fuente,
          version_fuente = excluded.version_fuente,
          actualizado_en = excluded.actualizado_en;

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
    'importadas_lote', v_batch,
    'publicada', p_final,
    'palabras_locales', v_total,
    'version', p_version
  );
end;
$$;

revoke all on function public.papa_caliente_sync_importar_lexico(jsonb,text,boolean)
  from public, anon, authenticated;
grant execute on function public.papa_caliente_sync_importar_lexico(jsonb,text,boolean)
  to service_role;
