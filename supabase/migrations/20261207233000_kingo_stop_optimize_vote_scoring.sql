-- STOP: reescribe la validación y puntuación como operaciones agregadas.
-- Evita subconsultas repetidas por cada respuesta, que provocaban esperas de
-- decenas de segundos y bloqueaban las consultas de estado de toda la sala.
create or replace function public.stop_votar(
  p_ced text, p_clave text, p_sala uuid, p_autor text, p_categoria text, p_valida boolean
)
returns jsonb language plpgsql security definer set search_path = public, extensions
as $function$
declare
  s public.stop_salas%rowtype;
  total_answers integer := 0;
  joined_players integer := 0;
  expected integer := 0;
  actual integer := 0;
  current_reviewer text;
  winners text[] := '{}';
  winner_ced text;
  partida uuid;
  month_key text;
  summary jsonb;
begin
  perform public._user(p_ced, p_clave);
  select * into s from public.stop_salas where id=p_sala for no key update;
  if not found or s.estado<>'revision' then raise exception 'La revisión ya terminó'; end if;
  if p_autor=p_ced then raise exception 'No puedes revisar tu propia respuesta'; end if;
  if not exists(select 1 from public.stop_jugadores where sala_id=p_sala and cedula=p_ced and unido) then raise exception 'No perteneces a esta sala'; end if;
  if not exists(select 1 from public.stop_respuestas r where r.sala_id=p_sala and r.cedula=p_autor and length(btrim(coalesce(r.respuestas->>p_categoria,'')))>0) then raise exception 'Esta respuesta no existe'; end if;

  with answer_counts as (
    select r.cedula,count(*)::integer answer_count
    from public.stop_respuestas r cross join lateral jsonb_each_text(r.respuestas) e
    where r.sala_id=p_sala and length(btrim(e.value))>0 group by r.cedula
  ), total as (select coalesce(sum(answer_count),0)::integer answer_count from answer_counts),
  vote_counts as (
    select v.revisor_cedula,count(*)::integer completed
    from public.stop_votos v where v.sala_id=p_sala group by v.revisor_cedula
  )
  select j.cedula into current_reviewer
  from public.stop_jugadores j cross join total t
  left join answer_counts own on own.cedula=j.cedula
  left join vote_counts vc on vc.revisor_cedula=j.cedula
  where j.sala_id=p_sala and j.unido
    and coalesce(vc.completed,0)<greatest(0,t.answer_count-coalesce(own.answer_count,0))
  order by j.unido_en nulls last,j.cedula limit 1;

  if current_reviewer is null then raise exception 'La validación ya está completa'; end if;
  if current_reviewer<>p_ced then raise exception 'Espera tu turno para validar las respuestas'; end if;

  insert into public.stop_votos(sala_id,revisor_cedula,autor_cedula,categoria,valida)
  values(p_sala,p_ced,p_autor,p_categoria,p_valida)
  on conflict(sala_id,revisor_cedula,autor_cedula,categoria)
  do update set valida=excluded.valida,votada_en=now();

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
          sum(case when coalesce(v.yes_n,0)>coalesce(v.no_n,0) then case when d.accepted_dup_n>1 then 50 else 100 end else 0 end)::integer score_n,
          sum(case when d.potential_dup_n>1 then 50 else 100 end)::integer potential_n,
          jsonb_agg(jsonb_build_object(
            'category',a.category,'answer',a.answer,
            'valid',coalesce(v.yes_n,0)>coalesce(v.no_n,0),
            'points',case when coalesce(v.yes_n,0)>coalesce(v.no_n,0) then case when d.accepted_dup_n>1 then 50 else 100 end else 0 end,
            'potential',case when d.potential_dup_n>1 then 50 else 100 end,
            'reason',case when coalesce(v.yes_n,0)<=coalesce(v.no_n,0) then 'Respuesta rechazada en la revisión'
              when d.accepted_dup_n>1 then 'Respuesta repetida: vale 50 puntos'
              else 'Respuesta válida y única: vale 100 puntos' end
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
$function$;

revoke all on function public.stop_votar(text,text,uuid,text,text,boolean) from public;
grant execute on function public.stop_votar(text,text,uuid,text,text,boolean) to anon,authenticated;
