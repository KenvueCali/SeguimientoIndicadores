-- Papa Caliente: diccionario híbrido local basado en Wikcionario español.
-- Migración aditiva: conserva salas, turnos, temporizadores, respuestas y premios existentes.

create table if not exists public.papa_caliente_lexico_es (
  palabra_normalizada text primary key,
  palabra text not null,
  etiquetas text[] not null default '{}',
  fuente text not null default 'WIKCIONARIO_ES',
  version_fuente text,
  actualizado_en timestamptz not null default now()
);

create index if not exists papa_caliente_lexico_etiquetas_gin
  on public.papa_caliente_lexico_es using gin(etiquetas);

create table if not exists public.papa_caliente_categoria_etiquetas (
  categoria text not null references public.papa_caliente_categorias(clave) on delete cascade,
  etiqueta text not null,
  creada_en timestamptz not null default now(),
  primary key (categoria, etiqueta)
);

alter table public.papa_caliente_diccionario
  add column if not exists fuente text not null default 'ADMIN';

alter table public.papa_caliente_respuestas
  add column if not exists fuente_validacion text not null default 'KINGO',
  add column if not exists version_lexico text;

create table if not exists public.papa_caliente_lexico_sync (
  id boolean primary key default true check (id),
  fuente text not null default 'WIKCIONARIO_ES',
  version_fuente text,
  palabras_cargadas bigint not null default 0,
  sincronizado_en timestamptz,
  licencia text not null default 'Wiktionary: CC BY-SA / GFDL; conservar atribución del conjunto importado'
);

create or replace function public.papa_caliente__normaliza(p_text text)
returns text
language sql
immutable
parallel safe
set search_path to 'public'
as $$
  select regexp_replace(
    translate(lower(btrim(coalesce(p_text,''))), 'áéíóúü', 'aeiouu'),
    '[^a-zñ0-9]', '', 'g'
  );
$$;

create or replace function public.papa_caliente_admin_etiquetas_guardar(
  p_admin text, p_categoria text, p_etiquetas text[]
) returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $$
declare v_count integer;
begin
  perform public._admin(p_admin);
  if not exists(select 1 from public.papa_caliente_categorias where clave=p_categoria and activa) then
    raise exception 'La categoría no existe o está inactiva';
  end if;
  delete from public.papa_caliente_categoria_etiquetas where categoria=p_categoria;
  insert into public.papa_caliente_categoria_etiquetas(categoria,etiqueta)
  select p_categoria, lower(btrim(x))
  from unnest(coalesce(p_etiquetas, array[]::text[])) x
  where length(btrim(x)) between 2 and 100
  on conflict do nothing;
  get diagnostics v_count = row_count;
  return jsonb_build_object('categoria',p_categoria,'etiquetas_guardadas',v_count);
end;
$$;

create or replace function public.papa_caliente_admin_importar_lexico(
  p_admin text, p_items jsonb, p_version text
) returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $$
declare v_count integer;
begin
  perform public._admin(p_admin);
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) > 5000 then
    raise exception 'La importación debe ser un arreglo de máximo 5.000 palabras por lote';
  end if;

  insert into public.papa_caliente_lexico_es(palabra_normalizada,palabra,etiquetas,fuente,version_fuente,actualizado_en)
  select public.papa_caliente__normaliza(x->>'palabra'),
         btrim(x->>'palabra'),
         coalesce(array(select lower(btrim(tag.value)) from jsonb_array_elements_text(coalesce(x->'etiquetas','[]'::jsonb)) as tag(value)),array[]::text[]),
         'WIKCIONARIO_ES',
         p_version,
         now()
  from jsonb_array_elements(p_items) x
  where length(btrim(coalesce(x->>'palabra',''))) between 2 and 50
    and public.papa_caliente__normaliza(x->>'palabra') <> ''
  on conflict(palabra_normalizada) do update
    set palabra=excluded.palabra,
        etiquetas=excluded.etiquetas,
        fuente=excluded.fuente,
        version_fuente=excluded.version_fuente,
        actualizado_en=now();

  get diagnostics v_count = row_count;
  insert into public.papa_caliente_lexico_sync(id,fuente,version_fuente,palabras_cargadas,sincronizado_en)
  values(true,'WIKCIONARIO_ES',p_version,v_count,now())
  on conflict(id) do update set fuente=excluded.fuente,version_fuente=excluded.version_fuente,
    palabras_cargadas=excluded.palabras_cargadas,sincronizado_en=excluded.sincronizado_en;
  return jsonb_build_object('importadas',v_count,'version',p_version);
end;
$$;

create or replace function public.papa_caliente_admin_estado(p_admin text)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $$
declare c public.papa_caliente_config%rowtype;
begin
  perform public._admin(p_admin);
  select * into c from public.papa_caliente_config where id=true;
  return jsonb_build_object(
    'max_jugadores',c.max_jugadores,
    'tiempos',c.tiempos_segundos,
    'premios',c.premios,
    'lexico',(select jsonb_build_object('fuente',fuente,'version',version_fuente,'palabras',palabras_cargadas,'sincronizado_en',sincronizado_en,'licencia',licencia) from public.papa_caliente_lexico_sync where id=true),
    'categorias',(select coalesce(jsonb_agg(jsonb_build_object(
      'clave',x.clave,'nombre',x.nombre,'tipo',x.tipo,'activa',x.activa,
      'palabras',(select count(*) from public.papa_caliente_diccionario d where d.categoria=x.clave),
      'etiquetas',(select coalesce(jsonb_agg(e.etiqueta order by e.etiqueta),'[]'::jsonb) from public.papa_caliente_categoria_etiquetas e where e.categoria=x.clave)
    ) order by x.nombre),'[]'::jsonb) from public.papa_caliente_categorias x)
  );
end;
$$;

create or replace function public.papa_caliente_responder(
  p_ced text, p_clave text, p_sala uuid, p_palabra text
) returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $$
declare
  s public.papa_caliente_salas%rowtype;
  t public.papa_caliente_turnos%rowtype;
  v_norm text;
  v_valid boolean := false;
  v_label text;
  v_source text := 'KINGO';
  v_lex_version text;
begin
  perform public._user(p_ced,p_clave);
  perform pg_advisory_xact_lock(hashtext(p_sala::text),hashtext(p_ced));
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or s.estado<>'jugando' or s.jugador_actual<>p_ced then
    raise exception 'No es tu turno';
  end if;
  select * into t from public.papa_caliente_turnos where sala_id=p_sala and ronda=s.ronda for update;
  if now()>=t.vence_en then
    return jsonb_build_object('valida',false,'expirado',true,'mensaje','Se agotó el tiempo. La sala está actualizando la eliminación.');
  end if;
  if t.estado<>'activo' then
    raise exception 'Ya enviaste una palabra válida. Debes pasar la papa antes de que termine el tiempo.';
  end if;
  if length(btrim(coalesce(p_palabra,'')))<2 or length(p_palabra)>50 then
    return jsonb_build_object('valida',false,'mensaje','Escribe una palabra de 2 a 50 caracteres.');
  end if;

  v_norm:=public.papa_caliente__normaliza(p_palabra);
  if position(public.papa_caliente__normaliza(t.letra) in v_norm)=0 then
    return jsonb_build_object('valida',false,'mensaje','La palabra debe contener la letra '||t.letra||' en cualquier posición.');
  end if;

  if exists(select 1 from public.papa_caliente_respuestas where sala_id=p_sala and palabra_normalizada=v_norm) then
    return jsonb_build_object('valida',false,'mensaje','Esa palabra ya fue utilizada en esta partida.');
  end if;

  select nombre into v_label from public.papa_caliente_categorias where clave=t.categoria;

  -- Prioridad 1: banco propio de KINGO.
  select exists(
    select 1 from public.papa_caliente_diccionario
    where categoria=t.categoria and palabra_normalizada=v_norm
  ) into v_valid;

  if v_valid then
    v_source := 'KINGO';
  else
    -- Prioridad 2: copia local sincronizada de Wikcionario.
    -- Prioridad 3: etiquetas temáticas mapeadas por administración.
    select exists(
      select 1
      from public.papa_caliente_lexico_es l
      where l.palabra_normalizada=v_norm
        and exists(
          select 1
          from public.papa_caliente_categoria_etiquetas ce
          where ce.categoria=t.categoria
            and ce.etiqueta=any(l.etiquetas)
        )
    ) into v_valid;

    if v_valid then
      v_source := 'WIKCIONARIO_ES';
      select version_fuente into v_lex_version
      from public.papa_caliente_lexico_sync where id=true;

      -- Aprendizaje: guardar en el banco de la categoría tras aceptación.
      insert into public.papa_caliente_diccionario(categoria,palabra,palabra_normalizada,creada_por,fuente)
      values(t.categoria,btrim(p_palabra),v_norm,'KINGO_AUTO','WIKCIONARIO_ES')
      on conflict(categoria,palabra_normalizada) do nothing;
    end if;
  end if;

  if not v_valid then
    return jsonb_build_object(
      'valida',false,
      'mensaje','La palabra no está registrada para '||coalesce(v_label,'esta categoría')||' en el banco KINGO ni en la copia local temática de Wikcionario.'
    );
  end if;

  insert into public.papa_caliente_respuestas(
    sala_id,turno_id,cedula,categoria,letra,palabra,palabra_normalizada,fuente_validacion,version_lexico
  ) values (
    p_sala,t.id,p_ced,t.categoria,t.letra,btrim(p_palabra),v_norm,v_source,v_lex_version
  );

  update public.papa_caliente_turnos
  set estado='respondido',respondido_en=now(),palabra=btrim(p_palabra),palabra_normalizada=v_norm
  where id=t.id;

  return jsonb_build_object(
    'valida',true,
    'fuente',v_source,
    'mensaje','¡Correcto! Palabra aceptada por '||
      case when v_source='KINGO' then 'el banco KINGO' else 'Wikcionario español' end||
      '. Elige a quién pasar la papa antes de que termine el tiempo.'
  );
end;
$$;

insert into public.papa_caliente_lexico_sync(id,fuente,version_fuente,palabras_cargadas)
values(true,'WIKCIONARIO_ES',null,0) on conflict(id) do nothing;

comment on table public.papa_caliente_lexico_es is
'Cache local de palabras y etiquetas importadas desde Wikcionario español. La partida consulta esta tabla; no depende de internet.';
comment on column public.papa_caliente_lexico_es.etiquetas is
'Etiquetas semánticas/taxonómicas de la entrada en Wikcionario, usadas para asociar palabras a categorías KINGO.';
