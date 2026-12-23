-- Expone únicamente las protecciones del jugador autenticado en su propia mano.
create or replace function public.papa_caliente_tarjetas_estado(
  p_ced text,
  p_clave text,
  p_sala uuid
)
returns jsonb
language plpgsql
security definer
set search_path to 'public','extensions'
as $function$
declare
  v_enabled boolean;
  v_player public.papa_caliente_jugadores%rowtype;
  v_now timestamptz:=clock_timestamp();
begin
  perform public._user(p_ced,p_clave);

  select tarjetas_habilitadas into v_enabled
  from public.papa_caliente_salas
  where id=p_sala and exists (
    select 1 from public.papa_caliente_jugadores
    where sala_id=p_sala and cedula=p_ced
  );

  if not found then raise exception 'No tienes acceso a esta sala'; end if;

  select * into v_player from public.papa_caliente_jugadores
  where sala_id=p_sala and cedula=p_ced;

  return jsonb_build_object(
    'habilitadas',coalesce(v_enabled,false),
    'maximo_mano',3,
    'efectos_activos',jsonb_build_object(
      'escudo',coalesce(v_player.escudo_disponible,false),
      'reflejo',coalesce(v_player.reflejo_disponible,false),
      'invisibilidad',coalesce(v_player.invisibilidad_hasta>v_now,false),
      'salvavidas',coalesce(v_player.salvavidas_disponible,false)
    ),
    'cartas',case when coalesce(v_enabled,false) then (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',i.id,'clave',i.tarjeta_clave,'nombre',c.nombre,
        'categoria',c.categoria,'descripcion',c.descripcion,
        'estado',i.estado,'origen',i.origen,'ronda',i.ronda_asignada,
        'asignada_en',i.asignada_en,'usada_en',i.usada_en
      ) order by i.asignada_en,i.id),'[]'::jsonb)
      from public.papa_caliente_tarjetas_inventario i
      join public.papa_caliente_tarjetas_catalogo c on c.clave=i.tarjeta_clave
      where i.sala_id=p_sala and i.jugador_cedula=p_ced
        and i.estado in ('disponible','usada')
    ) else '[]'::jsonb end
  );
end;
$function$;
