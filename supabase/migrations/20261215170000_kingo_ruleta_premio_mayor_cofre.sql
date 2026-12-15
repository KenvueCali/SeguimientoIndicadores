alter table public.ruleta_premios
  add column if not exists premio_mayor boolean not null default false;

create or replace function public.ruleta_admin_marcar_premio_mayor(
  p_admin text,
  p_id uuid,
  p_mayor boolean
) returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  c public.ruleta_config%rowtype;
  p public.ruleta_premios%rowtype;
begin
  perform public._admin(p_admin);
  select * into c from public.ruleta_config where id=true for update;
  if c.publicada and not c.pausada then
    raise exception 'Pausa la ruleta antes de cambiar el premio mayor';
  end if;
  select * into p from public.ruleta_premios where id=p_id for update;
  if p.id is null then raise exception 'No se encontró el premio'; end if;
  if coalesce(p_mayor,false) and (not p.activo or p.tipo not in ('puntos','giro_extra','reto','beneficio')) then
    raise exception 'El premio mayor debe ser un premio activo que otorgue una recompensa';
  end if;
  if coalesce(p_mayor,false) then
    update public.ruleta_premios set premio_mayor=false, actualizado_en=now() where premio_mayor and id<>p_id;
  end if;
  update public.ruleta_premios set premio_mayor=coalesce(p_mayor,false), actualizado_en=now() where id=p_id
  returning * into p;
  return to_jsonb(p);
end;
$$;

revoke all on function public.ruleta_admin_marcar_premio_mayor(text,uuid,boolean) from public;
grant execute on function public.ruleta_admin_marcar_premio_mayor(text,uuid,boolean) to anon, authenticated;

create or replace function public.ruleta_marcar_premio_mayor_snapshot()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  new.resultado_snapshot := coalesce(new.resultado_snapshot,'{}'::jsonb)
    || jsonb_build_object(
      'premio_mayor',
      coalesce((select p.premio_mayor from public.ruleta_premios p where p.id=new.premio_id),false)
    );
  return new;
end;
$$;

drop trigger if exists trg_ruleta_premio_mayor_snapshot on public.ruleta_participaciones;
create trigger trg_ruleta_premio_mayor_snapshot
before insert on public.ruleta_participaciones
for each row execute function public.ruleta_marcar_premio_mayor_snapshot();
