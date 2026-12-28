-- Guitar KINGO: difficulty-aware scoring, per-song leaderboard and KINGO POWER.
alter table public.guitar_kingo_canciones
  add column if not exists power_config jsonb not null default '{"enabled":false,"activation_key":"SPACE","pickup_every":12,"seconds_per_pickup":2,"max_seconds":20}'::jsonb;
alter table public.guitar_kingo_sesiones
  add column if not exists dificultad_jugada text not null default 'medio',
  add column if not exists precision numeric(5,2) not null default 0,
  add column if not exists mejor_combo integer not null default 0,
  add column if not exists power_notas jsonb not null default '[]'::jsonb,
  add column if not exists power_duracion_ms integer not null default 0,
  add column if not exists power_hits jsonb not null default '[]'::jsonb;

create or replace function public.guitar_kingo_notas_dificultad(p_notas jsonb,p_dificultad text)
returns jsonb language plpgsql immutable set search_path=public,extensions as $$
declare v_out jsonb:='[]'::jsonb; v_i integer:=0; v_extra integer:=0; v_a jsonb; v_b jsonb; v_gap numeric;
begin
 if p_dificultad not in ('facil','medio','dificil','extremo') then raise exception 'Dificultad no válida'; end if;
 if p_dificultad='medio' then return p_notas; end if;
 for v_a in select value from jsonb_array_elements(p_notas) order by (value->>'time')::numeric loop
   if p_dificultad<>'facil' or v_i%2=0 then v_out:=v_out||jsonb_build_array(v_a); end if;
   if p_dificultad in ('dificil','extremo') then
     select value into v_b from jsonb_array_elements(p_notas) order by (value->>'time')::numeric offset v_i+1 limit 1;
     if v_b is not null then
       v_gap:=(v_b->>'time')::numeric-(v_a->>'time')::numeric;
       if v_gap>=100 then
         if p_dificultad='dificil' then
           v_out:=v_out||jsonb_build_array(jsonb_build_object('time',round(((v_a->>'time')::numeric+(v_b->>'time')::numeric)/2),'lane',(((v_a->>'lane')::integer+1)%4)));
         else
           v_out:=v_out||jsonb_build_array(
             jsonb_build_object('time',round((v_a->>'time')::numeric+v_gap/4),'lane',(v_extra%5)),
             jsonb_build_object('time',round((v_a->>'time')::numeric+v_gap/2),'lane',((v_extra+1)%5)),
             jsonb_build_object('time',round((v_a->>'time')::numeric+v_gap*3/4),'lane',((v_extra+2)%5))
           ); v_extra:=v_extra+3;
         end if;
       end if;
     end if;
   end if;
   v_i:=v_i+1;
 end loop;
 select coalesce(jsonb_agg(x order by (x->>'time')::numeric),'[]'::jsonb) into v_out from jsonb_array_elements(v_out) x;
 return v_out;
end $$;

create or replace function public.guitar_kingo_admin_estado_v2(p_admin text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
begin
 perform public._admin(p_admin);
 return jsonb_build_object('songs',coalesce((select jsonb_agg(jsonb_build_object(
 'id',id,'title',titulo,'youtube_id',youtube_id,'bpm',bpm,'difficulty',dificultad,'notes',notas,
 'points',puntos_por_partida,'starts_at',inicia_en,'ends_at',termina_en,'status',estado,'groups',grupos,'power_config',power_config,'leaderboard',coalesce((select jsonb_agg(jsonb_build_object('name',u.nombre,'score',s.puntaje,'difficulty',s.dificultad_jugada,'accuracy',s.precision,'best_combo',s.mejor_combo) order by s.puntaje desc,s.precision desc,s.mejor_combo desc) from public.guitar_kingo_sesiones s join public.usuarios u on u.cedula=s.cedula where s.cancion_id=public.guitar_kingo_canciones.id and s.finalizada_en is not null and s.id=(select s2.id from public.guitar_kingo_sesiones s2 where s2.cancion_id=s.cancion_id and s2.cedula=s.cedula and s2.dificultad_jugada=s.dificultad_jugada and s2.finalizada_en is not null order by s2.puntaje desc,s2.finalizada_en asc limit 1)),'[]'::jsonb)
 ) order by creada_en desc) from public.guitar_kingo_canciones),'[]'::jsonb));
end $$;

create or replace function public.guitar_kingo_admin_guardar_v2(
 p_admin text,p_id uuid,p_titulo text,p_youtube_id text,p_bpm integer,p_notas jsonb,p_puntos integer,
 p_inicia_en timestamptz,p_termina_en timestamptz,p_estado text,p_grupos text[],p_power_config jsonb
) returns uuid language plpgsql security definer set search_path=public,extensions as $$
declare v_id uuid:=coalesce(p_id,gen_random_uuid()); v_note jsonb; v_power jsonb;
begin
 perform public._admin(p_admin);
 if length(trim(coalesce(p_titulo,''))) not between 2 and 120 then raise exception 'El título debe tener entre 2 y 120 caracteres'; end if;
 if coalesce(p_youtube_id,'') !~ '^[A-Za-z0-9_-]{11}$' then raise exception 'El enlace de YouTube no es válido'; end if;
 if p_bpm not between 40 and 240 then raise exception 'El BPM debe estar entre 40 y 240'; end if;
 if jsonb_typeof(p_notas)<>'array' or jsonb_array_length(p_notas) not between 1 and 5000 then raise exception 'Secuencia de notas no válida'; end if;
 for v_note in select value from jsonb_array_elements(p_notas) loop
   if coalesce((v_note->>'time')::numeric,-1)<0 or coalesce((v_note->>'lane')::integer,-1) not between 0 and 3 then raise exception 'Hay notas con posición o carril no válido'; end if;
 end loop;
 if p_puntos not between 0 and 1000 then raise exception 'Los puntos deben estar entre 0 y 1000'; end if;
 if p_inicia_en is null or p_termina_en is null or p_termina_en<=p_inicia_en then raise exception 'Configura un periodo de disponibilidad válido'; end if;
 if p_estado not in ('borrador','programada','publicada','pausada','finalizada') then raise exception 'Estado no válido'; end if;
 v_power:=coalesce(p_power_config,'{}'::jsonb);
 if coalesce((v_power->>'enabled')::boolean,false) and
   (coalesce((v_power->>'pickup_every')::integer,0) not between 3 and 100 or
    coalesce((v_power->>'seconds_per_pickup')::integer,0) not between 1 and 10 or
    coalesce((v_power->>'max_seconds')::integer,0) not between 5 and 60 or
    upper(coalesce(v_power->>'activation_key','SPACE')) not in ('SPACE','SHIFT','ENTER','A','S')) then
   raise exception 'Configuración de KINGO POWER no válida';
 end if;
 insert into public.guitar_kingo_canciones(id,titulo,youtube_id,bpm,dificultad,notas,puntos_por_partida,inicia_en,termina_en,estado,grupos,power_config,actualizada_en)
 values(v_id,trim(p_titulo),p_youtube_id,p_bpm,'medio',p_notas,p_puntos,p_inicia_en,p_termina_en,p_estado,coalesce(p_grupos,'{}'),v_power,now())
 on conflict(id) do update set titulo=excluded.titulo,youtube_id=excluded.youtube_id,bpm=excluded.bpm,notas=excluded.notas,
 puntos_por_partida=excluded.puntos_por_partida,inicia_en=excluded.inicia_en,termina_en=excluded.termina_en,
 estado=excluded.estado,grupos=excluded.grupos,power_config=excluded.power_config,actualizada_en=now();
 return v_id;
end $$;

create or replace function public.guitar_kingo_usuario_estado_v2(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
begin
 perform public._user(p_ced,p_clave);
 if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then raise exception 'El perfil creador no participa en este juego'; end if;
 return jsonb_build_object(
 'songs',coalesce((select jsonb_agg(jsonb_build_object(
  'id',c.id,'title',c.titulo,'youtube_id',c.youtube_id,'bpm',c.bpm,'points',c.puntos_por_partida,
  'starts_at',c.inicia_en,'ends_at',c.termina_en,'power_config',c.power_config,
  'leaderboard',coalesce((select jsonb_agg(jsonb_build_object('name',u.nombre,'score',s.puntaje,'difficulty',s.dificultad_jugada,'accuracy',s.precision,'best_combo',s.mejor_combo)
    order by s.puntaje desc,s.precision desc,s.mejor_combo desc,s.finalizada_en asc)
    from public.guitar_kingo_sesiones s join public.usuarios u on u.cedula=s.cedula
    where s.cancion_id=c.id and s.finalizada_en is not null
      and s.id=(select s2.id from public.guitar_kingo_sesiones s2 where s2.cancion_id=c.id and s2.cedula=s.cedula and s2.dificultad_jugada=s.dificultad_jugada and s2.finalizada_en is not null order by s2.puntaje desc,s2.finalizada_en asc limit 1)
  ),'[]'::jsonb)
 ) order by c.inicia_en) from public.guitar_kingo_canciones c
 where c.estado in ('publicada','programada') and now()>=c.inicia_en and now()<c.termina_en
 and (cardinality(c.grupos)=0 or exists(select 1 from unnest(c.grupos) g where g=p_ced))),'[]'::jsonb)
 );
end $$;

create or replace function public.guitar_kingo_iniciar_v2(p_ced text,p_clave text,p_cancion uuid,p_dificultad text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_song public.guitar_kingo_canciones%rowtype; v_partida uuid; v_session uuid; v_notes jsonb; v_duration bigint;
begin
 perform public._user(p_ced,p_clave);
 if p_dificultad not in ('facil','medio','dificil','extremo') then raise exception 'Selecciona una dificultad válida'; end if;
 perform pg_advisory_xact_lock(hashtext(p_ced));
 select * into v_song from public.guitar_kingo_canciones where id=p_cancion and estado in ('publicada','programada')
 and now()>=inicia_en and now()<termina_en and (cardinality(grupos)=0 or p_ced=any(grupos)) for share;
 if v_song.id is null then raise exception 'Esta canción no está disponible en este momento'; end if;
 v_notes:=public.guitar_kingo_notas_dificultad(v_song.notas,p_dificultad);
 select coalesce(max((value->>'time')::bigint),0) into v_duration from jsonb_array_elements(v_notes);
 insert into public.sala_juegos_partidas(cedula) values(p_ced) returning id into v_partida;
 insert into public.guitar_kingo_sesiones(partida_id,cancion_id,cedula,notas_totales,duracion_ms,dificultad_jugada)
 values(v_partida,v_song.id,p_ced,jsonb_array_length(v_notes),v_duration,p_dificultad) returning id into v_session;
 return jsonb_build_object('session_id',v_session,'partida_id',v_partida,'song',jsonb_build_object(
 'id',v_song.id,'title',v_song.titulo,'youtube_id',v_song.youtube_id,'bpm',v_song.bpm,'difficulty',p_dificultad,
 'notes',v_notes,'power_config',v_song.power_config));
end $$;

create or replace function public.guitar_kingo_finalizar_v2(
 p_ced text,p_clave text,p_sesion uuid,p_puntaje integer,p_aciertos integer,p_fallos integer,
 p_mejor_combo integer,p_power_notas jsonb,p_power_hit_notas jsonb,p_power_duracion_ms integer
) returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_s public.guitar_kingo_sesiones%rowtype; v_song public.guitar_kingo_canciones%rowtype;
 v_elapsed numeric; v_reward integer:=0; v_today integer:=0; v_month text:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
 v_power jsonb; v_valid_pickups integer:=0; v_accuracy numeric; v_power_hits integer:=0; v_max_power_hits integer:=0;
begin
 perform public._user(p_ced,p_clave); perform pg_advisory_xact_lock(hashtext(p_ced));
 select * into v_s from public.guitar_kingo_sesiones where id=p_sesion and cedula=p_ced and finalizada_en is null for update;
 if v_s.id is null then raise exception 'La partida no existe o ya fue cerrada'; end if;
 select * into v_song from public.guitar_kingo_canciones where id=v_s.cancion_id;
 v_elapsed:=extract(epoch from (clock_timestamp()-v_s.iniciada_en));
 if v_elapsed<greatest(10,(v_s.duracion_ms::numeric/1000)-3) then raise exception 'Debes completar la canción antes de guardar el resultado'; end if;
 if p_puntaje is null or p_puntaje<0 or p_puntaje>v_s.notas_totales*200 or
 p_aciertos is null or p_aciertos<0 or p_aciertos>v_s.notas_totales or p_fallos is null or p_fallos<0 or
 p_fallos>v_s.notas_totales or p_aciertos+p_fallos<>v_s.notas_totales or p_puntaje>p_aciertos*200 then
 raise exception 'Resultado de partida incompleto o no válido'; end if;
 v_power:=coalesce(v_song.power_config,'{}'::jsonb);
 if coalesce((v_power->>'enabled')::boolean,false) then
   if jsonb_typeof(coalesce(p_power_notas,'[]'::jsonb))<>'array' or jsonb_array_length(coalesce(p_power_notas,'[]'::jsonb))>p_aciertos or jsonb_typeof(coalesce(p_power_hit_notas,'[]'::jsonb))<>'array' or jsonb_array_length(coalesce(p_power_hit_notas,'[]'::jsonb))>p_aciertos then raise exception 'Registro de notas POWER no válido'; end if;
   select count(*) into v_valid_pickups from (select distinct (value)::integer idx from jsonb_array_elements_text(coalesce(p_power_notas,'[]'::jsonb))) q
   where idx>=0 and idx<v_s.notas_totales and ((idx+1)%coalesce((v_power->>'pickup_every')::integer,12)=0);
   if v_valid_pickups<>jsonb_array_length(coalesce(p_power_notas,'[]'::jsonb)) then raise exception 'Se detectaron notas POWER no válidas'; end if;
   select count(*) into v_power_hits from (select distinct (value)::integer idx from jsonb_array_elements_text(coalesce(p_power_hit_notas,'[]'::jsonb))) q where idx>=0 and idx<v_s.notas_totales;
   if v_power_hits<>jsonb_array_length(coalesce(p_power_hit_notas,'[]'::jsonb)) or v_power_hits>p_aciertos then raise exception 'Aciertos con multiplicador no válidos'; end if;
   v_max_power_hits:=ceil((p_power_duracion_ms::numeric/1000)*(v_song.bpm::numeric/60)*4)::integer+1;
   if v_power_hits>v_max_power_hits then raise exception 'Hay más notas x2 que las posibles durante el tiempo de poder'; end if;
   if p_power_duracion_ms<0 or p_power_duracion_ms>least(coalesce((v_power->>'max_seconds')::integer,20),v_valid_pickups*coalesce((v_power->>'seconds_per_pickup')::integer,2))*1000 then raise exception 'Duración POWER no válida'; end if;
   if p_puntaje>p_aciertos*100+v_power_hits*100 then raise exception 'El puntaje supera el multiplicador x2 permitido'; end if;
 else
   if jsonb_array_length(coalesce(p_power_notas,'[]'::jsonb))>0 or jsonb_array_length(coalesce(p_power_hit_notas,'[]'::jsonb))>0 or coalesce(p_power_duracion_ms,0)>0 then raise exception 'KINGO POWER no está habilitado'; end if;
   v_valid_pickups:=0;
 end if;
 v_accuracy:=case when v_s.notas_totales=0 then 0 else round(p_aciertos::numeric/v_s.notas_totales*100,2) end;
 select coalesce(sum(puntos),0)::integer into v_today from public.sala_juegos_recompensas
 where cedula=p_ced and (creada_en at time zone 'America/Bogota')::date=(now() at time zone 'America/Bogota')::date;
 if p_aciertos>0 then v_reward:=least(v_song.puntos_por_partida,greatest(0,100-v_today)); end if;
 update public.guitar_kingo_sesiones set finalizada_en=now(),puntaje=p_puntaje,aciertos=p_aciertos,fallos=p_fallos,
 puntos_otorgados=v_reward,precision=v_accuracy,mejor_combo=greatest(0,p_mejor_combo),
 power_notas=coalesce(p_power_notas,'[]'::jsonb),power_hits=coalesce(p_power_hit_notas,'[]'::jsonb),power_duracion_ms=greatest(0,p_power_duracion_ms) where id=p_sesion;
 update public.sala_juegos_partidas set finalizada_en=now(),puntaje=p_puntaje,puntos_otorgados=v_reward where id=v_s.partida_id;
 if v_reward>0 then
  insert into public.guitar_kingo_recompensas(sesion_id,cedula,puntos) values(p_sesion,p_ced,v_reward);
  insert into public.sala_juegos_recompensas(id,cedula,partida_id,mes,puntos)
  values(nextval('public.mecanografia_recompensas_id_seq'),p_ced,v_s.partida_id,v_month,v_reward);
 end if;
 return jsonb_build_object('score',p_puntaje,'hits',p_aciertos,'misses',p_fallos,'points_earned',v_reward,
 'points_today',v_today+v_reward,'points_remaining',greatest(0,100-v_today-v_reward),'month',v_month,
 'accuracy',v_accuracy,'best_combo',greatest(0,p_mejor_combo),'power_pickups',v_valid_pickups,'difficulty',v_s.dificultad_jugada);
end $$;
