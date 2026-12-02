update public.game_zones
set scene_config=jsonb_set(scene_config,'{spawn}','{"x":50,"y":82}'::jsonb,true),
    updated_at=now()
where slug='selva-secretos';