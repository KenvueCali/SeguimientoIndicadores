-- Limita las activaciones de tarjetas a una por jugador y ronda.
-- El índice parcial es transaccional: si una activación duplicada intenta
-- insertar el evento, toda la RPC revierte también el consumo del inventario.
create unique index if not exists papa_caliente_una_tarjeta_por_jugador_ronda
  on public.papa_caliente_tarjetas_eventos (sala_id, jugador_cedula, ronda)
  where tipo_evento = 'tarjeta_activada';

comment on index public.papa_caliente_una_tarjeta_por_jugador_ronda is
  'KINGO Papa Caliente: máximo una activación de tarjeta por jugador en cada ronda.';
