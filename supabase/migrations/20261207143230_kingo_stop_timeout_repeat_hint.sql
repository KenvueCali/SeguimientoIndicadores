do $$
declare fn text;
begin
 fn:=pg_get_functiondef('public.stop_votar(text,text,uuid,text,text,boolean)'::regprocedure);
 fn:=replace(fn,
   '''ended_at'',now(),',
   '''ended_at'',now(),''reason'',case when s.stop_en >= s.ronda_iniciada_en + make_interval(secs=>s.tiempo_limite_segundos) then ''Tiempo agotado; considerar repetir'' else null end,');
 if position('' || 'reason' || '' in fn)=0 then raise exception 'No se pudo añadir la recomendación de repetición al resumen STOP'; end if;
 execute fn;
end $$;