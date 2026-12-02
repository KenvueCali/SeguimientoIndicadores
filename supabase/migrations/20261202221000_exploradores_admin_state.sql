create or replace function public.game_admin_state(p_admin text)
returns jsonb language plpgsql security definer set search_path=public,extensions as $$
declare v_world public.game_worlds%rowtype;
begin
  perform public._admin(p_admin);
  select * into v_world from public.game_worlds where slug='exploradores-latam';
  if v_world.id is null then return jsonb_build_object('exists',false); end if;
  return jsonb_build_object(
    'exists',true,
    'world',to_jsonb(v_world),
    'zones',coalesce((
      select jsonb_agg(jsonb_build_object(
        'id',z.id,'slug',z.slug,'name',z.name,'status',z.status,'sort_order',z.sort_order,
        'npc_count',(select count(*) from public.game_npcs n where n.zone_id=z.id and n.active),
        'object_count',(select count(*) from public.game_objects o where o.zone_id=z.id and o.active),
        'missions',coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'title',m.title,'status',m.status,'reward_points',m.reward_points,'objective_count',jsonb_array_length(m.objectives)) order by m.sort_order) from public.game_missions m where m.zone_id=z.id),'[]'::jsonb)
      ) order by z.sort_order) from public.game_zones z where z.world_id=v_world.id
    ),'[]'::jsonb),
    'latest_publication',(select jsonb_build_object('version',cv.version_number,'published_at',gp.published_at,'status',gp.status) from public.game_publications gp join public.game_content_versions cv on cv.id=gp.version_id where gp.world_id=v_world.id order by gp.published_at desc limit 1)
  );
end $$;
revoke all on function public.game_admin_state(text) from public,anon,authenticated;
grant execute on function public.game_admin_state(text) to anon,authenticated;