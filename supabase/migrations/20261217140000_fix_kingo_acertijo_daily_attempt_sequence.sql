-- Fix daily allowance reset without reusing the lifetime unique attempt number.
-- The daily count remains scoped to America/Bogota; stored intento continues
-- increasing for each (acertijo_id, cedula) pair to satisfy its unique constraint.
create or replace function public.kingo_acertijo_responder(p_ced text, p_clave text, p_id uuid, p_respuesta text)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'extensions'
as $function$
declare
 a public.kingo_acertijos%rowtype;
 v_used integer;
 v_answer text;
 v_correct boolean;
 v_name text;
 v_try integer;
 v_seq integer;
begin
 perform public._user(p_ced,p_clave);
 if length(trim(coalesce(p_respuesta,'')))<1 or length(trim(p_respuesta))>200 then
  raise exception 'Escribe una respuesta válida';
 end if;
 perform pg_advisory_xact_lock(hashtext(p_id::text),hashtext(p_ced));
 select * into a from public.kingo_acertijos where id=p_id for update;
 if a.id is null or a.estado not in ('programado','activo') or now()<a.inicia_en or now()>=a.termina_en then
  raise exception 'Este acertijo no está disponible';
 end if;
 if a.ganador_cedula is not null then
  return jsonb_build_object('won',false,'closed',true,'winner_name',a.ganador_nombre);
 end if;
 select count(*) into v_used
 from public.kingo_acertijo_intentos
 where acertijo_id=p_id and cedula=p_ced
 and creado_en >= ((now() at time zone 'America/Bogota')::date::timestamp at time zone 'America/Bogota');
 if v_used>=3 then
  raise exception 'Ya utilizaste tus tres oportunidades de hoy. Podrás intentarlo nuevamente mañana.';
 end if;
 select coalesce(max(intento),0)+1 into v_seq
 from public.kingo_acertijo_intentos
 where acertijo_id=p_id and cedula=p_ced;
 v_try:=v_used+1;
 v_answer:=public._kingo_normaliza_respuesta(p_respuesta);
 v_correct:=v_answer=a.respuesta_hash or v_answer=any(a.respuestas_aceptadas);
 insert into public.kingo_acertijo_intentos(acertijo_id,cedula,intento,respuesta,correcto)
 values(p_id,p_ced,v_seq,left(trim(p_respuesta),200),v_correct);
 if v_correct then
  select nombre into v_name from public.usuarios where cedula=p_ced;
  update public.kingo_acertijos
  set ganador_cedula=p_ced,ganador_nombre=v_name,ganado_en=now(),estado='finalizado',actualizado_en=now()
  where id=p_id;
  if a.puntos>0 then
   insert into public.ajustes_puntos_admin(cedula,categoria,puntos,motivo,mes,creado_por)
   values(p_ced,'sala_juegos',a.puntos,'Ganador: La pregunta del millón — '||a.titulo,to_char(now() at time zone 'America/Bogota','YYYY-MM'),'KINGO');
  end if;
  return jsonb_build_object('won',true,'closed',true,'winner_name',v_name,'points',a.puntos,'attempts_used',v_try,'attempts_left',3-v_try,'challenge_title',a.titulo);
 end if;
 return jsonb_build_object('won',false,'closed',false,'attempts_used',v_try,'attempts_left',3-v_try,'message',case when v_try=3 then 'Agotaste tus tres oportunidades de hoy. Podrás volver a intentarlo mañana.' else 'Esa no es la respuesta. Revisa las pistas y vuelve a intentarlo.' end);
end
$function$;
