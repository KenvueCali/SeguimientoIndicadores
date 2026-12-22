-- Papa Caliente: feed público de eventos visuales, separado del inventario privado.
-- Nunca devuelve eventos de reparto ni el contenido de las manos.

begin;

create or replace function public.papa_caliente_tarjetas_eventos_estado(
  p_ced text,
  p_clave text,
  p_sala uuid,
  p_desde_id bigint default 0
)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $$
declare
  v_events jsonb;
  v_last bigint;
begin
  perform public._user(p_ced,p_clave);

  if not exists(
    select 1 from public.papa_caliente_jugadores
    where sala_id=p_sala and cedula=p_ced
  ) then
    raise exception 'No tienes acceso a esta sala';
  end if;

  select coalesce(max(id),greatest(0,coalesce(p_desde_id,0)))
  into v_last
  from (
    select e.id
    from public.papa_caliente_tarjetas_eventos e
    where e.sala_id=p_sala
      and e.id>greatest(0,coalesce(p_desde_id,0))
      and e.tipo_evento in (
        'tarjeta_activada','tarjeta_resuelta','circulacion','inicio_secuencia'
      )
    order by e.id desc
    limit 20
  ) recent;

  select coalesce(jsonb_agg(x.evento order by x.id),'[]'::jsonb)
  into v_events
  from (
    select e.id,
      jsonb_build_object(
        'id',e.id,
        'tipo',e.tipo_evento,
        'actor',coalesce(actor.nombre,'Participante'),
        'tarjeta',coalesce(c.nombre,e.tarjeta_clave),
        'objetivo',target.nombre,
        'ronda',e.ronda,
        'creado_en',e.creado_en,
        'datos',jsonb_strip_nulls(jsonb_build_object(
          'resultado',case when e.datos ? 'resultado' then e.datos->>'resultado' end,
          'animacion',case when e.datos ? 'animacion' then e.datos->>'animacion' end,
          'sentido',case when e.datos ? 'sentido' then e.datos->>'sentido' end,
          'nueva_ronda',case when e.datos ? 'nueva_ronda' then (e.datos->>'nueva_ronda')::boolean end,
          'desde',case when e.datos ? 'desde' then (
            select j.nombre from public.papa_caliente_jugadores j
            where j.sala_id=p_sala and j.cedula=e.datos->>'desde'
          ) end,
          'hacia',case when e.datos ? 'hacia' then (
            select j.nombre from public.papa_caliente_jugadores j
            where j.sala_id=p_sala and j.cedula=e.datos->>'hacia'
          ) end
        ))
      ) as evento
    from public.papa_caliente_tarjetas_eventos e
    left join public.papa_caliente_jugadores actor
      on actor.sala_id=e.sala_id and actor.cedula=e.jugador_cedula
    left join public.papa_caliente_tarjetas_catalogo c on c.clave=e.tarjeta_clave
    left join public.papa_caliente_jugadores target
      on target.sala_id=e.sala_id and target.cedula=e.datos->>'objetivo'
    where e.sala_id=p_sala
      and e.id>greatest(0,coalesce(p_desde_id,0))
      and e.tipo_evento in (
        'tarjeta_activada','tarjeta_resuelta','circulacion','inicio_secuencia'
      )
    order by e.id desc
    limit 20
  ) x;

  return jsonb_build_object('eventos',v_events,'ultimo_id',v_last);
end;
$$;

revoke all on function public.papa_caliente_tarjetas_eventos_estado(text,text,uuid,bigint)
  from public,anon,authenticated;
grant execute on function public.papa_caliente_tarjetas_eventos_estado(text,text,uuid,bigint)
  to anon,authenticated;

commit;
