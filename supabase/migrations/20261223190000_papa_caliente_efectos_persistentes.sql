-- Estado persistente para los efectos defensivos y temporales de Papa Caliente.
-- Esta migración prepara el modelo servidor; los efectos solo se habilitan en UI
-- cuando la RPC correspondiente los aplica y valida.
alter table public.papa_caliente_salas
  add column if not exists reloj_congelado_hasta timestamptz;

alter table public.papa_caliente_jugadores
  add column if not exists escudo_disponible boolean not null default false,
  add column if not exists reflejo_disponible boolean not null default false,
  add column if not exists invisibilidad_hasta timestamptz,
  add column if not exists salvavidas_disponible boolean not null default false,
  add column if not exists silencio_siguiente_turno boolean not null default false,
  add column if not exists penalizacion_respuesta_segundos integer not null default 0,
  add column if not exists doble_recompensa_pendiente boolean not null default false,
  add column if not exists segunda_oportunidad_pendiente boolean not null default false;

alter table public.papa_caliente_jugadores
  drop constraint if exists papa_caliente_penalizacion_respuesta_check;

alter table public.papa_caliente_jugadores
  add constraint papa_caliente_penalizacion_respuesta_check
  check (penalizacion_respuesta_segundos between 0 and 10);

comment on column public.papa_caliente_jugadores.escudo_disponible is
  'Bloquea una agresión dirigida y se consume al proteger al jugador.';
comment on column public.papa_caliente_jugadores.reflejo_disponible is
  'Devuelve una agresión dirigida una sola vez, sin permitir ciclos.';
comment on column public.papa_caliente_jugadores.invisibilidad_hasta is
  'Instante hasta el que el jugador no puede ser objetivo de agresiones.';
comment on column public.papa_caliente_jugadores.salvavidas_disponible is
  'Evita una eliminación por expiración global una sola vez.';
comment on column public.papa_caliente_jugadores.silencio_siguiente_turno is
  'Impide activar tarjetas durante el siguiente turno del jugador.';
comment on column public.papa_caliente_jugadores.penalizacion_respuesta_segundos is
  'Reducción pendiente del tiempo individual, máximo diez segundos.';
comment on column public.papa_caliente_jugadores.doble_recompensa_pendiente is
  'Duplica la puntuación interna de la siguiente respuesta válida.';
comment on column public.papa_caliente_jugadores.segunda_oportunidad_pendiente is
  'Permite un tercer intento tras dos respuestas incorrectas.';
