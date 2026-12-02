-- Editor administrativo de misiones de Exploradores LATAM.
-- Los cambios quedan en borrador y requieren publicación explícita.
create or replace function public.game_admin_save_mission(
  p_admin text,p_id uuid,p_zone_slug text,p_npc_slug text,p_slug text,
  p_title text,p_summary text,p_instructions text,p_objectives jsonb,
  p_hints jsonb,p_reward_points integer,p_sort_order integer default 0
) returns jsonb
language plpgsql security definer set search_path=public,extensions as $$
declare
  v_world public.game_worlds%rowtype; v_zone public.game_zones%rowtype;
  v_npc public.game_npcs%rowtype; v_mission public.game_missions%rowtype;
  v_id uuid; v_obj jsonb; v_slug text;
begin
  perform public._admin(p_admin);
  select * into v_world from public.game_worlds where slug='exploradores-latam';
  if v_world.id is null then raise exception 'Mundo no encontrado'; end if;
  select * into v_zone from public.game_zones where world_id=v_world.id and slug=p_zone_slug;
  if v_zone.id is null then raise exception 'Selecciona un escenario válido'; end if;
  v_slug:=lower(trim(coalesce(p_slug,'')));
  if v_slug !~ '^[a-z0-9]+(-[a-z0-9]+)*$' then raise exception 'El identificador debe usar minúsculas, números y guiones'; end if;
  if length(trim(coalesce(p_title,'')))<3 then raise exception 'El título debe tener al menos 3 caracteres'; end if;
  if p_reward_points is null or p_reward_points<0 or p_reward_points>1000 then raise exception 'Los puntos deben estar entre 0 y 1000'; end if;
  if jsonb_typeof(coalesce(p_objectives,'[]'::jsonb))<>'array' or jsonb_array_length(coalesce(p_objectives,'[]'::jsonb))=0 then
    raise exception 'Agrega al menos un objetivo a la misión';
  end if;
  if jsonb_typeof(coalesce(p_hints,'[]'::jsonb))<>'array' then raise exception 'Las pistas deben ser una lista'; end if;
  if p_npc_slug is not null and trim(p_npc_slug)<>'' then
    select * into v_npc from public.game_npcs where zone_id=v_zone.id and slug=p_npc_slug and active;
    if v_npc.id is null then raise exception 'El personaje asignado no existe en ese escenario'; end if;
  end if;
  for v_obj in select value from jsonb_array_elements(p_objectives) loop
    if coalesce(v_obj->>'id','') !~ '^[a-z0-9]+(-[a-z0-9]+)*$'
       or coalesce(v_obj->>'label','')='' or coalesce(v_obj->>'target','')='' then
      raise exception 'Cada objetivo requiere id, etiqueta y destino válidos';
    end if;
    if v_obj->>'type'='talk_npc' then
      if not exists(select 1 from public.game_npcs where zone_id=v_zone.id and slug=v_obj->>'target' and active) then
        raise exception 'Un objetivo menciona un personaje que no está activo en el escenario';
      end if;
    elsif v_obj->>'type'='inspect_object' then
      if not exists(select 1 from public.game_objects where zone_id=v_zone.id and slug=v_obj->>'target' and active) then
        raise exception 'Un objetivo menciona un objeto que no está activo en el escenario';
      end if;
    else raise exception 'Tipo de objetivo no válido: usa talk_npc o inspect_object';
    end if;
  end loop;
  if p_id is null then
    insert into public.game_missions(zone_id,npc_id,slug,title,summary,instructions,objectives,hints,reward_points,status,sort_order)
    values(v_zone.id,v_npc.id,v_slug,trim(p_title),coalesce(p_summary,''),coalesce(p_instructions,''),p_objectives,coalesce(p_hints,'[]'::jsonb),p_reward_points,'draft',coalesce(p_sort_order,0))
    returning * into v_mission;
  else
    select * into v_mission from public.game_missions where id=p_id and zone_id=v_zone.id for update;
    if v_mission.id is null then raise exception 'La misión que intentas editar no existe en ese escenario'; end if;
    update public.game_missions set npc_id=v_npc.id,slug=v_slug,title=trim(p_title),
      summary=coalesce(p_summary,''),instructions=coalesce(p_instructions,''),
      objectives=p_objectives,hints=coalesce(p_hints,'[]'::jsonb),
      reward_points=p_reward_points,status='draft',sort_order=coalesce(p_sort_order,0),updated_at=now()
    where id=p_id returning * into v_mission;
  end if;
  insert into public.game_rewards(mission_id,reward_type,amount,label)
  values(v_mission.id,'game_points',p_reward_points,'Recompensa de misión')
  on conflict(mission_id,reward_type) do update set amount=excluded.amount;
  return jsonb_build_object('saved',true,'id',v_mission.id,'status',v_mission.status);
end $$;

create or replace function public.game_admin_archive_mission(p_admin text,p_id uuid)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_count integer;
begin
  perform public._admin(p_admin);
  update public.game_missions m set status='archived',updated_at=now()
  where m.id=p_id and exists(
    select 1 from public.game_zones z join public.game_worlds w on w.id=z.world_id
    where z.id=m.zone_id and w.slug='exploradores-latam'
  );
  get diagnostics v_count=row_count;
  if v_count=0 then raise exception 'No se encontró la misión'; end if;
  return jsonb_build_object('archived',true,'id',p_id);
end $$;

create or replace function public.game_admin_state(p_admin text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_world public.game_worlds%rowtype;
begin
  perform public._admin(p_admin);
  select * into v_world from public.game_worlds where slug='exploradores-latam';
  if v_world.id is null then return jsonb_build_object('exists',false); end if;
  return jsonb_build_object(
    'exists',true,'world',to_jsonb(v_world),
    'zones',coalesce((
      select jsonb_agg(jsonb_build_object(
        'id',z.id,'slug',z.slug,'name',z.name,'status',z.status,'sort_order',z.sort_order,
        'npcs',coalesce((select jsonb_agg(jsonb_build_object('slug',n.slug,'name',n.name) order by n.name) from public.game_npcs n where n.zone_id=z.id and n.active),'[]'::jsonb),
        'npc_count',(select count(*) from public.game_npcs n where n.zone_id=z.id and n.active),
        'object_count',(select count(*) from public.game_objects o where o.zone_id=z.id and o.active),
        'objects',coalesce((select jsonb_agg(jsonb_build_object('slug',o.slug,'name',o.name,'object_type',o.object_type) order by o.name) from public.game_objects o where o.zone_id=z.id and o.active),'[]'::jsonb),
        'missions',coalesce((select jsonb_agg(jsonb_build_object(
          'id',m.id,'slug',m.slug,'title',m.title,'summary',m.summary,'instructions',m.instructions,
          'npc_slug',n.slug,'objectives',m.objectives,'hints',m.hints,'status',m.status,
          'reward_points',m.reward_points,'sort_order',m.sort_order,
          'objective_count',jsonb_array_length(m.objectives)
        ) order by m.sort_order) from public.game_missions m left join public.game_npcs n on n.id=m.npc_id where m.zone_id=z.id),'[]'::jsonb)
      ) order by z.sort_order) from public.game_zones z where z.world_id=v_world.id
    ),'[]'::jsonb),
    'latest_publication',(select jsonb_build_object('version',cv.version_number,'published_at',gp.published_at,'status',gp.status) from public.game_publications gp join public.game_content_versions cv on cv.id=gp.version_id where gp.world_id=v_world.id order by gp.published_at desc limit 1)
  );
end $$;

revoke all on function public.game_admin_save_mission(text,uuid,text,text,text,text,text,text,jsonb,jsonb,integer,integer) from public,anon,authenticated;
revoke all on function public.game_admin_archive_mission(text,uuid) from public,anon,authenticated;
revoke all on function public.game_admin_state(text) from public,anon,authenticated;
grant execute on function public.game_admin_save_mission(text,uuid,text,text,text,text,text,text,jsonb,jsonb,integer,integer) to anon,authenticated;
grant execute on function public.game_admin_archive_mission(text,uuid) to anon,authenticated;
grant execute on function public.game_admin_state(text) to anon,authenticated;
