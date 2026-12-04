create or replace function public.obtener_firma_diploma()
returns text
language sql
security definer
set search_path = public
as $$
  select coalesce((select valor->>'firma' from public.config_app where clave='firma_diploma_incentivos' limit 1), '');
$$;

create or replace function public.admin_guardar_firma_diploma(p_admin text, p_firma text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._admin(p_admin);
  if p_firma is null or length(p_firma) > 200000 or p_firma !~ '^data:image/png;base64,' then
    raise exception 'La firma debe ser una imagen PNG válida.';
  end if;
  insert into public.config_app(clave, valor, updated_at)
  values ('firma_diploma_incentivos', jsonb_build_object('firma', p_firma), now())
  on conflict (clave) do update
    set valor=excluded.valor, updated_at=now();
  return jsonb_build_object('ok', true, 'updated_at', now());
end;
$$;

grant execute on function public.obtener_firma_diploma() to anon, authenticated;
grant execute on function public.admin_guardar_firma_diploma(text,text) to anon, authenticated;
