-- KinGo STOP: revisión simultánea, persistencia de votos y cierre automático a los 60 segundos.
ALTER TABLE public.stop_salas ADD COLUMN IF NOT EXISTS stop_by_cedula text;

CREATE OR REPLACE FUNCTION public.stop_presionar(p_ced text, p_clave text, p_sala uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare s public.stop_salas%rowtype; r jsonb; cat text;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.stop_salas where id=p_sala for update;
 if s.estado<>'jugando' then raise exception 'La ronda ya terminó'; end if;
 if s.ronda_iniciada_en + make_interval(secs=>s.tiempo_limite_segundos)<=now() then
   update public.stop_salas set estado='revision',stop_en=now(),stop_by_cedula=p_ced where id=p_sala; return;
 end if;
 select respuestas into r from public.stop_respuestas where sala_id=p_sala and cedula=p_ced;
 if r is null then raise exception 'Completa todos los campos antes de presionar STOP'; end if;
 for cat in select jsonb_array_elements_text(s.categorias) loop if length(btrim(coalesce(r->>cat,'')))=0 then raise exception 'Completa el campo % antes de presionar STOP',cat; end if; end loop;
 update public.stop_salas set estado='revision',stop_en=now() where id=p_sala;
end; $function$
;
CREATE OR REPLACE FUNCTION public.stop_votar(p_ced text, p_clave text, p_sala uuid, p_autor text, p_categoria text, p_valida boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  s public.stop_salas%rowtype;
  total_answers integer := 0;
  joined_players integer := 0;
  expected integer := 0;
  actual integer := 0;
  winners text[] := '{}';
  winner_ced text;
  partida uuid;
  month_key text;
  summary jsonb;
begin
  perform public._user(p_ced, p_clave);
  select * into s from public.stop_salas where id=p_sala for no key update;
  if not found or s.estado<>'revision' then raise exception 'La revisión ya terminó'; end if;
  if not exists(select 1 from public.stop_jugadores where sala_id=p_sala and cedula=p_ced and unido) then
    raise exception 'No perteneces a esta sala';
  end if;
  -- Revisión simultánea: cada jugador puede guardar su voto en paralelo.
  -- p_autor NULL ejecuta el cálculo automático sin añadir ni cambiar votos.
  if p_autor is not null then
    if p_autor=p_ced then raise exception 'No puedes revisar tu propia respuesta'; end if;
    if p_categoria is null or not exists(
      select 1 from public.stop_respuestas r
      where r.sala_id=p_sala and r.cedula=p_autor
        and length(btrim(coalesce(r.respuestas->>p_categoria,'')))>0
    ) then raise exception 'Esta respuesta no existe'; end if;
    insert into public.stop_votos(sala_id,revisor_cedula,autor_cedula,categoria,valida)
    values(p_sala,p_ced,p_autor,p_categoria,p_valida)
    on conflict(sala_id,revisor_cedula,autor_cedula,categoria) do nothing;
  end if;

  select coalesce(sum(x.answer_count),0)::integer,count(*) filter(where j.unido)::integer
  into total_answers,joined_players
  from public.stop_jugadores j
  left join (
    select r.cedula,count(*)::integer answer_count
    from public.stop_respuestas r cross join lateral jsonb_each_text(r.respuestas) e
    where r.sala_id=p_sala and length(btrim(e.value))>0 group by r.cedula
  ) x on x.cedula=j.cedula
  where j.sala_id=p_sala;
  expected:=total_answers*greatest(0,joined_players-1);
  select count(*)::integer into actual from public.stop_votos where sala_id=p_sala;

  if expected>0 and actual>=expected then
    update public.stop_salas
    set estado=case when ronda_actual<rondas_totales then 'entre_rondas' else 'finalizada' end
    where id=p_sala and estado='revision' returning * into s;

    if found then
      with answer_rows as (
        select r.cedula,e.key category,e.value answer,
          lower(regexp_replace(btrim(e.value),'[[:space:]]+',' ','g')) answer_norm
        from public.stop_respuestas r cross join lateral jsonb_each_text(r.respuestas) e
        where r.sala_id=p_sala and length(btrim(e.value))>0
      ), vote_counts as (
        select v.autor_cedula,v.categoria,
          count(*) filter(where v.valida)::integer yes_n,
          count(*) filter(where not v.valida)::integer no_n
        from public.stop_votos v where v.sala_id=p_sala group by v.autor_cedula,v.categoria
      ), duplicate_counts as (
        select a.category,a.answer_norm,count(*)::integer potential_dup_n,
          count(*) filter(where coalesce(v.yes_n,0)>coalesce(v.no_n,0))::integer accepted_dup_n
        from answer_rows a left join vote_counts v on v.autor_cedula=a.cedula and v.categoria=a.category
        group by a.category,a.answer_norm
      ), scored as (
        select a.cedula,
          sum(case when coalesce(v.yes_n,0)>coalesce(v.no_n,0) then case when d.accepted_dup_n>1 then 5 else 10 end else -1 end)::integer score_n,
          sum(case when d.potential_dup_n>1 then 5 else 10 end)::integer potential_n,
          jsonb_agg(jsonb_build_object(
            'category',a.category,'answer',a.answer,
            'valid',coalesce(v.yes_n,0)>coalesce(v.no_n,0),
            'points',case when coalesce(v.yes_n,0)>coalesce(v.no_n,0) then case when d.accepted_dup_n>1 then 5 else 10 end else -1 end,
            'potential',case when d.potential_dup_n>1 then 5 else 10 end,
            'reason',case when coalesce(v.yes_n,0)<=coalesce(v.no_n,0) then 'Respuesta rechazada en la revisión'
              when d.accepted_dup_n>1 then 'Respuesta repetida: vale 5 puntos'
              else 'Respuesta válida y única: vale 10 puntos' end
          ) order by a.category) detail
        from answer_rows a
        left join vote_counts v on v.autor_cedula=a.cedula and v.categoria=a.category
        join duplicate_counts d on d.category=a.category and d.answer_norm=a.answer_norm
        group by a.cedula
      ), player_scores as (
        select j.cedula,coalesce(sc.score_n,0)::integer score_n,
          coalesce(sc.potential_n,0)::integer potential_n,coalesce(sc.detail,'[]'::jsonb) detail
        from public.stop_jugadores j left join scored sc on sc.cedula=j.cedula
        where j.sala_id=p_sala and j.unido
      )
      update public.stop_jugadores j
      set puntos_ronda=ps.score_n,puntos_potenciales=ps.potential_n,
        puntos_perdidos=greatest(ps.potential_n-ps.score_n,0),detalle_puntos=ps.detail,
        puntos_sesion=j.puntos_sesion+ps.score_n,
        potencial_sesion=j.potencial_sesion+ps.potential_n,
        perdidos_sesion=j.perdidos_sesion+greatest(ps.potential_n-ps.score_n,0)
      from player_scores ps where j.sala_id=p_sala and j.cedula=ps.cedula;

      select jsonb_build_object(
        'round',s.ronda_actual,'letter',s.letra,'ended_at',now(),
        'reason',case when s.stop_en>=s.ronda_iniciada_en+make_interval(secs=>s.tiempo_limite_segundos)
          then 'Tiempo agotado; considerar repetir' else null end,
        'players',(select coalesce(jsonb_agg(jsonb_build_object(
          'cedula',j.cedula,'name',j.nombre,'points',j.puntos_ronda,'potential',j.puntos_potenciales,
          'lost',j.puntos_perdidos,'session_points',j.puntos_sesion,'detail',j.detalle_puntos
        ) order by j.nombre),'[]'::jsonb) from public.stop_jugadores j where j.sala_id=p_sala and j.unido)
      ) into summary;

      if s.ronda_actual<s.rondas_totales then
        update public.stop_salas set resumen_rondas=resumen_rondas||jsonb_build_array(summary) where id=p_sala;
      else
        select coalesce(array_agg(j.cedula),'{}') into winners
        from public.stop_jugadores j
        where j.sala_id=p_sala and j.unido
          and j.puntos_sesion=(select max(j2.puntos_sesion) from public.stop_jugadores j2 where j2.sala_id=p_sala and j2.unido)
          and (select max(j2.puntos_sesion) from public.stop_jugadores j2 where j2.sala_id=p_sala and j2.unido)>0;

        if cardinality(winners)>0 and s.puntos_ganador>0 then
          month_key:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
          foreach winner_ced in array winners loop
            insert into public.sala_juegos_partidas(cedula,iniciada_en,finalizada_en,puntaje,puntos_otorgados)
            select winner_ced,s.iniciada_en,now(),least(j.puntos_sesion,500),s.puntos_ganador
            from public.stop_jugadores j where j.sala_id=p_sala and j.cedula=winner_ced
            returning id into partida;
            insert into public.sala_juegos_recompensas(cedula,partida_id,mes,puntos)
            values(winner_ced,partida,month_key,s.puntos_ganador);
          end loop;
        end if;
        update public.stop_salas
        set resumen_rondas=resumen_rondas||jsonb_build_array(summary),ganador_cedulas=winners
        where id=p_sala;
      end if;
    end if;
  end if;

  return jsonb_build_object('votes_received',actual,'votes_required',expected,'finished',expected>0 and actual>=expected);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.stop_revision_timeout(p_ced text, p_clave text, p_sala uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE s public.stop_salas%rowtype; inserted_count integer := 0;
BEGIN
  PERFORM public._user(p_ced,p_clave);
  SELECT * INTO s FROM public.stop_salas WHERE id=p_sala FOR UPDATE;
  IF NOT FOUND OR s.estado <> 'revision' THEN RETURN jsonb_build_object('finished',false,'reason','La revisión ya terminó'); END IF;
  IF NOT EXISTS (SELECT 1 FROM public.stop_jugadores WHERE sala_id=p_sala AND cedula=p_ced AND unido) THEN RAISE EXCEPTION 'No perteneces a esta sala'; END IF;
  IF s.stop_en IS NULL OR s.stop_en + interval '60 seconds' > now() THEN
    RETURN jsonb_build_object('finished',false,'remaining_seconds',CASE WHEN s.stop_en IS NULL THEN 60 ELSE greatest(0,ceil(extract(epoch FROM (s.stop_en + interval '60 seconds' - now())))::integer) END);
  END IF;
  INSERT INTO public.stop_votos(sala_id,revisor_cedula,autor_cedula,categoria,valida)
  SELECT p_sala, reviewer.cedula, author.cedula, answer.key, false
  FROM public.stop_jugadores reviewer
  JOIN public.stop_respuestas response ON response.sala_id=reviewer.sala_id
  JOIN public.stop_jugadores author ON author.sala_id=response.sala_id AND author.cedula=response.cedula
  CROSS JOIN LATERAL jsonb_each_text(response.respuestas) answer
  WHERE reviewer.sala_id=p_sala AND reviewer.unido AND author.unido
    AND reviewer.cedula<>author.cedula AND length(btrim(answer.value))>0
  ON CONFLICT(sala_id,revisor_cedula,autor_cedula,categoria) DO NOTHING;
  GET DIAGNOSTICS inserted_count = ROW_COUNT;
  PERFORM public.stop_votar(p_ced,p_clave,p_sala,NULL,NULL,false);
  RETURN jsonb_build_object('finished',true,'auto_invalidated',inserted_count);
END;
$function$
;
CREATE OR REPLACE FUNCTION public.stop_estado(p_ced text, p_clave text, p_sala uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  s public.stop_salas%rowtype;
  expected integer;
  response_count integer;
  summary jsonb;
  winners text[]:='{}';
  winner_ced text;
  partida uuid;
  month_key text;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.stop_salas where id=p_sala;

  if s.id is null or not exists(
    select 1 from public.stop_jugadores
    where sala_id=p_sala and cedula=p_ced and unido
  ) then
    raise exception 'No perteneces a esta sala';
  end if;
  if s.estado='revision' and s.stop_en is not null and s.stop_en + interval '60 seconds' <= now() then
    perform public.stop_revision_timeout(p_ced,p_clave,p_sala);
    select * into s from public.stop_salas where id=p_sala;
  end if;

  if s.estado='jugando'
     and s.ronda_iniciada_en+make_interval(secs=>s.tiempo_limite_segundos)<=now() then
    update public.stop_salas
       set estado='revision',stop_en=now()
     where id=p_sala
       and estado='jugando'
       and ronda_iniciada_en+make_interval(secs=>tiempo_limite_segundos)<=now()
     returning * into s;

    if found then
      select count(*) into response_count from public.stop_respuestas where sala_id=p_sala;
      select coalesce(sum(x.answer_count),0)::integer into expected
      from (
        select r.cedula,count(*)::integer answer_count
        from public.stop_respuestas r
        cross join lateral jsonb_each_text(r.respuestas) e
        where r.sala_id=p_sala and length(btrim(e.value))>0
        group by r.cedula
      ) x;

      if response_count=0 or expected=0 then
        update public.stop_jugadores
        set puntos_ronda=0,puntos_potenciales=0,puntos_perdidos=0,detalle_puntos='[]'::jsonb
        where sala_id=p_sala;
        summary:=jsonb_build_object(
          'round',s.ronda_actual,'letter',s.letra,'ended_at',now(),
          'reason','Tiempo agotado sin respuestas para revisar',
          'players',(select coalesce(jsonb_agg(jsonb_build_object(
            'cedula',j.cedula,'name',j.nombre,'points',0,'potential',0,'lost',0,'detail','[]'::jsonb
          ) order by j.nombre),'[]'::jsonb) from public.stop_jugadores j where j.sala_id=p_sala and j.unido)
        );
        if s.ronda_actual<s.rondas_totales then
          update public.stop_salas
          set resumen_rondas=resumen_rondas||jsonb_build_array(summary),estado='entre_rondas'
          where id=p_sala returning * into s;
        else
          select coalesce(array_agg(j.cedula),'{}') into winners
          from public.stop_jugadores j
          where j.sala_id=p_sala and j.unido
            and j.puntos_sesion=(select max(j2.puntos_sesion) from public.stop_jugadores j2 where j2.sala_id=p_sala and j2.unido)
            and (select max(j2.puntos_sesion) from public.stop_jugadores j2 where j2.sala_id=p_sala and j2.unido)>0;

          if cardinality(winners)>0 and s.puntos_ganador>0 then
            month_key:=to_char(now() at time zone 'America/Bogota','YYYY-MM');
            foreach winner_ced in array winners loop
              insert into public.sala_juegos_partidas(cedula,iniciada_en,finalizada_en,puntaje,puntos_otorgados)
              select winner_ced,s.iniciada_en,now(),least(j.puntos_sesion,500),s.puntos_ganador
              from public.stop_jugadores j where j.sala_id=p_sala and j.cedula=winner_ced
              returning id into partida;
              insert into public.sala_juegos_recompensas(cedula,partida_id,mes,puntos)
              values(winner_ced,partida,month_key,s.puntos_ganador);
            end loop;
          end if;

          update public.stop_salas
          set resumen_rondas=resumen_rondas||jsonb_build_array(summary),estado='finalizada',ganador_cedulas=winners
          where id=p_sala returning * into s;
        end if;
      end if;
    else
      select * into s from public.stop_salas where id=p_sala;
    end if;
  end if;

  return jsonb_build_object(
    'room',jsonb_build_object(
      'id',s.id,'code',s.codigo,'creator',s.creador_cedula,'status',s.estado,
      'categories',s.categorias,'letter',s.letra,'points_winner',s.puntos_ganador,
      'stop_at',s.stop_en,'stop_by',s.stop_by_cedula,'validation_limit',60,'winners',to_jsonb(s.ganador_cedulas),
      'round',s.ronda_actual,'rounds_total',s.rondas_totales,
      'time_limit',s.tiempo_limite_segundos,'round_started_at',s.ronda_iniciada_en,
      'rounds_summary',s.resumen_rondas,
      'remaining_seconds',case when s.estado='jugando'
        then greatest(0,ceil(extract(epoch from (
          s.ronda_iniciada_en+make_interval(secs=>s.tiempo_limite_segundos)-now()
        )))::integer) else 0 end
    ),
    'me',p_ced,
    'players',coalesce((
      select jsonb_agg(jsonb_build_object(
        'cedula',j.cedula,'name',j.nombre,'joined',j.unido,'points',j.puntos_ronda,
        'potential',j.puntos_potenciales,'lost',j.puntos_perdidos,'detail',j.detalle_puntos,
        'session_points',j.puntos_sesion,'session_potential',j.potencial_sesion,
        'session_lost',j.perdidos_sesion
      ) order by j.unido_en nulls last,j.nombre)
      from public.stop_jugadores j where j.sala_id=p_sala
    ),'[]'::jsonb),
    'my_answers',(select r.respuestas from public.stop_respuestas r where r.sala_id=p_sala and r.cedula=p_ced),
    'answers',case when s.estado in ('revision','entre_rondas','finalizada') then coalesce((
      select jsonb_agg(jsonb_build_object('cedula',r.cedula,'name',j.nombre,'answers',r.respuestas) order by j.nombre)
      from public.stop_respuestas r
      join public.stop_jugadores j on j.sala_id=r.sala_id and j.cedula=r.cedula
      where r.sala_id=p_sala
    ),'[]'::jsonb) else '[]'::jsonb end,
    'votes',case when s.estado in ('revision','entre_rondas','finalizada') then coalesce((
      select jsonb_agg(jsonb_build_object('reviewer',v.revisor_cedula,'author',v.autor_cedula,'category',v.categoria,'valid',v.valida))
      from public.stop_votos v where v.sala_id=p_sala and v.revisor_cedula=p_ced
    ),'[]'::jsonb) else '[]'::jsonb end,
    'validation',(
      with answer_counts as (
        select r.cedula,count(*)::integer answer_count
        from public.stop_respuestas r
        cross join lateral jsonb_each_text(r.respuestas) e
        where r.sala_id=p_sala and length(btrim(e.value))>0
        group by r.cedula
      ),
      total as (select coalesce(sum(answer_count),0)::integer answer_count from answer_counts),
      vote_counts as (
        select v.revisor_cedula,count(*)::integer completed
        from public.stop_votos v where v.sala_id=p_sala group by v.revisor_cedula
      ),
      review_stats as (
        select j.cedula,j.nombre,
          row_number() over(order by j.unido_en nulls last,j.cedula) as orden,
          greatest(0,t.answer_count-coalesce(ac.answer_count,0))::integer as required,
          coalesce(vc.completed,0)::integer as completed
        from public.stop_jugadores j
        cross join total t
        left join answer_counts ac on ac.cedula=j.cedula
        left join vote_counts vc on vc.revisor_cedula=j.cedula
        where j.sala_id=p_sala and j.unido
      ),
      current_turn as (
        select rs.cedula from review_stats rs
        where rs.completed<rs.required
        order by rs.orden limit 1
      )
      select jsonb_build_object(
        'current_reviewer',null,
        'queue',coalesce((
          select jsonb_agg(jsonb_build_object(
            'cedula',q.cedula,'name',q.nombre,'required',q.required,'completed',q.completed,
            'status',case when q.completed>=q.required then 'completed' else 'active' end
          ) order by q.orden)
          from review_stats q where q.required>0
        ),'[]'::jsonb)
      )
    )
  );
end;
$function$
;

REVOKE ALL ON FUNCTION public.stop_revision_timeout(text,text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.stop_revision_timeout(text,text,uuid) TO anon, authenticated;
COMMENT ON FUNCTION public.stop_revision_timeout(text,text,uuid) IS
'After 60 seconds of review, records missing votes as invalid and finalizes scoring atomically.';
