-- Habilitar Sala de juegos para todos los perfiles autenticados, incluido creador/admin.
do $migration$
declare v_def text; v_old text;
begin
  v_old := 'if v_user.rol=''creador'' then raise exception ''El perfil creador no participa en la Sala de juegos''; end if;';
  select pg_get_functiondef('public.sala_juegos_usuario(text,text)'::regprocedure) into v_def;
  if position(v_old in v_def)=0 then raise exception 'No se encontró el bloqueo de perfil en sala_juegos_usuario'; end if;
  execute replace(v_def,v_old,'');

  v_old := E'  if exists(select 1 from public.usuarios where cedula=p_ced and rol=''creador'') then\n    raise exception ''El perfil creador no participa en la Sala de juegos'';\n  end if;';
  select pg_get_functiondef('public.sala_juegos_iniciar_partida(text,text)'::regprocedure) into v_def;
  if position(v_old in v_def)=0 then raise exception 'No se encontró el bloqueo de perfil en sala_juegos_iniciar_partida'; end if;
  execute replace(v_def,v_old,'');

  select pg_get_functiondef('public.sala_juegos_finalizar_partida(text,text,uuid,integer)'::regprocedure) into v_def;
  if position(v_old in v_def)=0 then raise exception 'No se encontró el bloqueo de perfil en sala_juegos_finalizar_partida'; end if;
  execute replace(v_def,v_old,'');

  select pg_get_functiondef('public.pacman_config_usuario(text,text)'::regprocedure) into v_def;
  if position(v_old in v_def)=0 then raise exception 'No se encontró el bloqueo de perfil en pacman_config_usuario'; end if;
  execute replace(v_def,v_old,'');

  select pg_get_functiondef('public.pacman_recompensa_reclamar(text,text,integer)'::regprocedure) into v_def;
  if position(v_old in v_def)=0 then raise exception 'No se encontró el bloqueo de perfil en pacman_recompensa_reclamar'; end if;
  execute replace(v_def,v_old,'');
end
$migration$;

-- Exponer configuración de meta/recompensa tanto al jugador como al administrador.
do $migration$
declare v_def text; v_old text; v_new text;
begin
  select pg_get_functiondef('public.pacman_config_usuario(text,text)'::regprocedure) into v_def;
  v_old := E'    ''images'',coalesce((select jsonb_agg((select p.imagen_data from public.pacman_personajes p where p.enemigo=slots.slot) order by slots.slot) from generate_series(1,4) as slots(slot)),''[]''::jsonb)\n  );';
  v_new := E'    ''images'',coalesce((select jsonb_agg((select p.imagen_data from public.pacman_personajes p where p.enemigo=slots.slot) order by slots.slot) from generate_series(1,4) as slots(slot)),''[]''::jsonb),\n    ''target_score'',coalesce((select valor_int from public.configuracion_ranking where clave=''pacman_meta_puntaje''),1000),\n    ''reward_points'',coalesce((select valor_int from public.configuracion_ranking where clave=''pacman_puntos_recompensa''),100)\n  );';
  if position(v_old in v_def)=0 then raise exception 'No se pudo actualizar la configuración de usuario Pac-Man'; end if;
  execute replace(v_def,v_old,v_new);

  select pg_get_functiondef('public.pacman_admin_estado(text)'::regprocedure) into v_def;
  v_old := E'    ''images'',coalesce((select jsonb_agg(imagen_data order by enemigo) from public.pacman_personajes),''[]''::jsonb)\n  );';
  v_new := E'    ''images'',coalesce((select jsonb_agg(imagen_data order by enemigo) from public.pacman_personajes),''[]''::jsonb),\n    ''target_score'',coalesce((select valor_int from public.configuracion_ranking where clave=''pacman_meta_puntaje''),1000),\n    ''reward_points'',coalesce((select valor_int from public.configuracion_ranking where clave=''pacman_puntos_recompensa''),100)\n  );';
  if position(v_old in v_def)=0 then raise exception 'No se pudo actualizar la configuración admin Pac-Man'; end if;
  execute replace(v_def,v_old,v_new);
end
$migration$;
notify pgrst,'reload schema';
