-- Keep the daily three-attempt limit in the RPC, while allowing the
-- lifetime sequence number stored in each challenge/user history to grow.
alter table public.kingo_acertijo_intentos
  drop constraint if exists kingo_acertijo_intentos_intento_check;

alter table public.kingo_acertijo_intentos
  add constraint kingo_acertijo_intentos_intento_check
  check (intento >= 1);
