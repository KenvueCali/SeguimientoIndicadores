-- Defense-in-depth for Papa Caliente Wikcionario tables.
-- Browser roles have no direct table privileges; access remains through validated SECURITY DEFINER RPCs.
alter table public.papa_caliente_lexico_es enable row level security;
alter table public.papa_caliente_categoria_etiquetas enable row level security;
alter table public.papa_caliente_lexico_sync enable row level security;
alter table public.papa_caliente_lexico_es_staging enable row level security;

revoke all privileges on table
  public.papa_caliente_lexico_es,
  public.papa_caliente_categoria_etiquetas,
  public.papa_caliente_lexico_sync,
  public.papa_caliente_lexico_es_staging
from public, anon, authenticated;

-- Intentionally do not FORCE ROW LEVEL SECURITY: trusted SECURITY DEFINER
-- RPCs owned by postgres must continue to read/write these internal tables.
