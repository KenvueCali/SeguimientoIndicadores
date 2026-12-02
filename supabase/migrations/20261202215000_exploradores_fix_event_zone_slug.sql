create or replace function public._game_record_event(p_type text,p_id text,p_event text,p_mission_id uuid,p_objective_id text,p_target_slug text,p_zone_slug text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare
  v_world public.game_worlds%rowtype; v_zone public.game_zones%rowtype;
  v_mission public.game_missions%rowtype; v_um public.game_user_missions%rowtype;
  v_objective jsonb; v_all integer; v_done integer; v_reward integer:=0; v_new_reward boolean:=false;
begin
  select * into v_world from public.game_worlds where slug='exploradores-latam';
  if v_world.id is null then raise exception 'Aventura no disponible'; end if;
  select * into v_zone from public.game_zones where world_id=v_world.id and slug=p_zone_slug
    and (status='published' or p_type='tester');
  if v_zone.id is null then raise exception 'Zona no disponible'; end if;

  if p_event='mission_accept' then
    select * into v_mission from public.game_missions
     where id=p_mission_id and zone_id=v_zone.id
       and (status='published' or p_type='tester');
    if v_mission.id is null then raise exception 'Misión no disponible'; end if;
    insert into public.game_user_missions(principal_type,principal_id,mission_id,status,accepted_at)
    values(p_type,p_id,p_mission_id,'active',now())
    on conflict(principal_type,principal_id,mission_id)
    do update set status=case when game_user_missions.status='completed' then 'completed' else 'active' end,
      accepted_at=coalesce(game_user_missions.accepted_at,now()),updated_at=now();
    insert into public.game_event_log(principal_type,principal_id,world_id,zone_id,mission_id,event_type)
    values(p_type,p_id,v_world.id,v_zone.id,p_mission_id,p_event);
  elsif p_event='objective_complete' then
    select * into v_mission from public.game_missions where id=p_mission_id and zone_id=v_zone.id
      and (status='published' or p_type='tester');
    select * into v_um from public.game_user_missions where principal_type=p_type and principal_id=p_id and mission_id=p_mission_id for update;
    if v_mission.id is null or v_um.id is null or v_um.status<>'active' then raise exception 'Primero debes aceptar esta misión'; end if;
    select elem into v_objective from jsonb_array_elements(v_mission.objectives) elem
      where elem->>'id'=p_objective_id and elem->>'target'=p_target_slug limit 1;
    if v_objective is null then raise exception 'Objetivo no válido para esta misión'; end if;
    if v_objective->>'type'='talk_npc' and not exists(select 1 from public.game_npcs where zone_id=v_zone.id and slug=p_target_slug and active) then raise exception 'Personaje no válido'; end if;
    if v_objective->>'type'='inspect_object' and not exists(select 1 from public.game_objects where zone_id=v_zone.id and slug=p_target_slug and active) then raise exception 'Objeto no válido'; end if;
    update public.game_user_missions set objective_state=jsonb_set(objective_state,array[p_objective_id],'true'::jsonb,true),updated_at=now()
      where id=v_um.id;
    select count(*) into v_all from jsonb_array_elements(v_mission.objectives);
    select count(*) into v_done from jsonb_array_elements(v_mission.objectives) e
      where coalesce((select (um.objective_state->>(e->>'id'))::boolean from public.game_user_missions um where um.id=v_um.id),false);
    if v_all>0 and v_done>=v_all then
      update public.game_user_missions set status='completed',completed_at=coalesce(completed_at,now()),updated_at=now() where id=v_um.id;
      select coalesce(amount,v_mission.reward_points) into v_reward from public.game_rewards where mission_id=v_mission.id and reward_type='game_points';
      if not found then v_reward:=v_mission.reward_points; end if;
      insert into public.game_reward_history(principal_type,principal_id,mission_id,reward_type,amount)
      values(p_type,p_id,v_mission.id,'game_points',v_reward)
      on conflict(principal_type,principal_id,mission_id,reward_type) do nothing;
      v_new_reward:=found;
      if v_new_reward then
        update public.game_user_progress set game_points=game_points+v_reward,updated_at=now(),last_event_at=now()
         where principal_type=p_type and principal_id=p_id and world_id=v_world.id;
      end if;
    end if;
    insert into public.game_event_log(principal_type,principal_id,world_id,zone_id,mission_id,event_type,event_payload)
    values(p_type,p_id,v_world.id,v_zone.id,p_mission_id,p_event,jsonb_build_object('objective_id',p_objective_id,'target',p_target_slug));
  elsif p_event='hint_used' then
    update public.game_user_missions set hints_used=hints_used+1,updated_at=now()
     where principal_type=p_type and principal_id=p_id and mission_id=p_mission_id and status='active';
    if not found then raise exception 'Acepta la misión para solicitar pistas'; end if;
    insert into public.game_event_log(principal_type,principal_id,world_id,zone_id,mission_id,event_type)
    values(p_type,p_id,v_world.id,v_zone.id,p_mission_id,p_event);
  elsif p_event='zone_enter' then
    update public.game_user_progress set current_zone_id=v_zone.id,updated_at=now(),last_event_at=now()
     where principal_type=p_type and principal_id=p_id and world_id=v_world.id;
    insert into public.game_event_log(principal_type,principal_id,world_id,zone_id,event_type)
    values(p_type,p_id,v_world.id,v_zone.id,p_event);
  else
    raise exception 'Evento no reconocido';
  end if;
  return public._game_state(p_type,p_id,p_type='tester');
end $$;
