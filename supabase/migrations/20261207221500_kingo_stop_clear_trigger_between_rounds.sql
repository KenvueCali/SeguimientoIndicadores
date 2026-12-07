-- Evita que el jugador que cerró una ronda anterior aparezca como quien cerró la siguiente.
CREATE OR REPLACE FUNCTION public.stop_iniciar(p_ced text, p_clave text, p_sala uuid, p_letra text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare s public.stop_salas%rowtype; n integer; alphabet text:='ABCDEFGHIJKLMNÑOPQRSTUVWXYZ'; letter text; next_round integer;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.stop_salas where id=p_sala for update;
 if s.creador_cedula<>p_ced then raise exception 'Solo el creador puede iniciar la ronda'; end if;
 if s.estado not in ('lobby','entre_rondas') then raise exception 'La ronda no está lista para iniciar'; end if;
 select count(*) into n from public.stop_jugadores where sala_id=p_sala and unido;
 if n<2 then raise exception 'Se necesitan al menos 2 jugadores'; end if;
 next_round:=case when s.estado='entre_rondas' then s.ronda_actual+1 else 1 end;
 if next_round>s.rondas_totales then raise exception 'La sesión ya completó todas sus rondas'; end if;
 if upper(coalesce(p_letra,'ALEATORIA'))='ALEATORIA' then letter:=substr(alphabet,1+floor(random()*length(alphabet))::integer,1);
 else letter:=upper(btrim(p_letra)); if length(letter)<>1 or position(letter in alphabet)=0 then raise exception 'Selecciona una letra válida'; end if; end if;
 delete from public.stop_votos where sala_id=p_sala;
 delete from public.stop_respuestas where sala_id=p_sala;
 update public.stop_jugadores set puntos_ronda=0,puntos_potenciales=0,puntos_perdidos=0,detalle_puntos='[]'::jsonb where sala_id=p_sala;
 update public.stop_salas set estado='jugando',letra=letter,ronda_actual=next_round,
   iniciada_en=coalesce(iniciada_en,now()),ronda_iniciada_en=now(),stop_en=null,stop_by_cedula=null where id=p_sala;
 return jsonb_build_object('letter',letter,'round',next_round,'rounds',s.rondas_totales);
end; $function$
;
