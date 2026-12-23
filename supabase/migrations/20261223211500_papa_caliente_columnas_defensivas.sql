-- Estados persistentes de las protecciones de Papa Caliente.
alter table public.papa_caliente_jugadores
  add column if not exists escudo_disponible boolean not null default false,
  add column if not exists reflejo_disponible boolean not null default false,
  add column if not exists invisibilidad_hasta timestamptz,
  add column if not exists salvavidas_disponible boolean not null default false;
