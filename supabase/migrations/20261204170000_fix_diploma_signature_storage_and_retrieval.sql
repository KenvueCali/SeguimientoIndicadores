create or replace function public.obtener_firma_diploma()
returns text
language sql
security definer
set search_path = ''
as $$
  select coalesce(
    (select ca.valor->>'firma'
       from public.config_app as ca
      where ca.clave = 'firma_diploma_incentivos'
      limit 1),
    ''
  );
$$;

create or replace function public.admin_guardar_firma_diploma(p_admin text, p_firma text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public._admin(p_admin);

  if p_firma is null
     or length(p_firma) < 1500
     or length(p_firma) > 2000000
     or p_firma !~ '^data:image/png;base64,[A-Za-z0-9+/]+={0,2}$' then
    raise exception 'La firma debe ser una imagen PNG válida de hasta 2 MB.';
  end if;

  insert into public.config_app(clave, valor, updated_at)
  values (
    'firma_diploma_incentivos',
    jsonb_build_object('firma', p_firma),
    now()
  )
  on conflict (clave) do update
    set valor = excluded.valor,
        updated_at = now();

  return jsonb_build_object('ok', true, 'updated_at', now());
end;
$$;

revoke execute on function public.obtener_firma_diploma() from public;
revoke execute on function public.admin_guardar_firma_diploma(text,text) from public;
grant execute on function public.obtener_firma_diploma() to anon, authenticated;
grant execute on function public.admin_guardar_firma_diploma(text,text) to anon, authenticated;
