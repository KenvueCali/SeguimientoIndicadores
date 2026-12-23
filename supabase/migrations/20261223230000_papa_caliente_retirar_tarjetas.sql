-- Papa Caliente: retire the card system without deleting historical records.
-- Disable distribution and remove any residual card effects from all rooms/players.
drop trigger if exists papa_caliente_tarjetas_reparto_trigger
  on public.papa_caliente_salas;

update public.papa_caliente_salas
set tarjetas_habilitadas = false,
    tarjetas_config = '{}'::jsonb,
    sentido_circulacion = 1,
    proxima_penalizacion_segundos = 0,
    reloj_congelado_hasta = null,
    reloj_congelado_global_restante = null,
    reloj_congelado_turno_restante = null;

update public.papa_caliente_jugadores
set exclusion_hasta_ronda = null,
    escudo_disponible = false,
    reflejo_disponible = false,
    invisibilidad_hasta = null,
    salvavidas_disponible = false,
    segunda_oportunidad_disponible = false,
    doble_recompensa_disponible = false,
    silencio_siguiente_turno = false,
    silencio_aplicado_turno_id = null;

-- Prevent direct RPC use of the retired card system.
revoke execute on function public.papa_caliente_tarjeta_activar(text, text, uuid, uuid, text)
  from public, anon, authenticated;
revoke execute on function public.papa_caliente_tarjetas_configurar(text, text, uuid, boolean)
  from public, anon, authenticated;
revoke execute on function public.papa_caliente_tarjetas_estado(text, text, uuid)
  from public, anon, authenticated;
revoke execute on function public.papa_caliente_tarjetas_eventos_estado(text, text, uuid, bigint)
  from public, anon, authenticated;
revoke execute on function public.papa_caliente__tarjetas_repartir(uuid, text, integer, text, integer)
  from public, anon, authenticated;
revoke execute on function public.papa_caliente__tarjetas_repartir_trigger()
  from public, anon, authenticated;
