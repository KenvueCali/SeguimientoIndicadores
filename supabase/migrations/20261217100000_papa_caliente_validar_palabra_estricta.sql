-- Reject inputs containing spaces, punctuation or symbols before normalization.
-- This prevents strings such as "m a r" or punctuation-only variants from
-- collapsing into a valid dictionary entry.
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
  if not found or s.estado<>'jugando' or s.jugador_actual<>p_ced then raise exception 'No es tu turno'; end if;
  select * into t from public.papa_caliente_turnos where sala_id=p_sala and ronda=s.ronda for update;
  if now()>=t.vence_en then
    return jsonb_build_object('valida',false,'expirado',true,'mensaje','Se agotó el tiempo. La sala está actualizando la eliminación.');
  end if;
  if t.estado<>'activo' then raise exception 'Ya enviaste una palabra válida. Debes pasar la papa antes de que termine el tiempo.'; end if;
  if length(btrim(coalesce(p_palabra,'')))<2 or length(btrim(p_palabra))>50
     or btrim(p_palabra) !~ '^[A-Za-zÁÉÍÓÚÜÑáéíóúüñ]{2,50}$' then
    return jsonb_build_object('valida',false,'mensaje','Escribe una sola palabra válida, de 2 a 50 letras y sin espacios ni signos.');
  end if;

  v_norm:=public.papa_caliente__normaliza(p_palabra);
  if position(public.papa_caliente__normaliza(t.letra) in v_norm)=0 then
    return jsonb_build_object('valida',false,'mensaje','La palabra debe contener la letra '||t.letra||' en cualquier posición.');
  end if;
  if exists(select 1 from public.papa_caliente_respuestas where sala_id=p_sala and palabra_normalizada=v_norm) then
    return jsonb_build_object('valida',false,'mensaje','Esa palabra ya fue utilizada en esta partida.');
  end if;

  select nombre into v_label from public.papa_caliente_categorias where clave=t.categoria;
  select exists(select 1 from public.papa_caliente_diccionario where categoria=t.categoria and palabra_normalizada=v_norm) into v_valid;
  if v_valid then
    v_source := 'KINGO';
  else
    select exists(
      select 1 from public.papa_caliente_lexico_es l
      where l.palabra_normalizada=v_norm
        and exists(
          select 1 from public.papa_caliente_categoria_etiquetas ce
          where ce.categoria=t.categoria and ce.etiqueta=any(l.etiquetas)
        )
    ) into v_valid;

    if v_valid then
      v_source := 'WIKCIONARIO_ES';
      select version_fuente into v_lex_version from public.papa_caliente_lexico_sync where id=true;
      insert into public.papa_caliente_diccionario(categoria,palabra,palabra_normalizada,creada_por,fuente)
      values(t.categoria,btrim(p_palabra),v_norm,'KINGO_AUTO','WIKCIONARIO_ES')
      on conflict(categoria,palabra_normalizada) do nothing;
    end if;
  end if;

  if not v_valid then
    return jsonb_build_object('valida',false,'mensaje','La palabra no está registrada para '||coalesce(v_label,'esta categoría')||' en el banco KINGO ni en la copia local temática de Wikcionario.');
  end if;

  insert into public.papa_caliente_respuestas(
    sala_id,turno_id,cedula,categoria,letra,palabra,palabra_normalizada,fuente_validacion,version_lexico
  ) values(p_sala,t.id,p_ced,t.categoria,t.letra,btrim(p_palabra),v_norm,v_source,v_lex_version);

  update public.papa_caliente_turnos
  set estado='respondido',respondido_en=now(),palabra=btrim(p_palabra),palabra_normalizada=v_norm
  where id=t.id;

  return jsonb_build_object(
    'valida',true,'fuente',v_source,
    'mensaje','¡Correcto! Palabra aceptada por '||
      case when v_source='KINGO' then 'el banco KINGO' else 'Wikcionario español' end||
      '. Elige a quién pasar la papa antes de que termine el tiempo.'
  );
end;
$$;
