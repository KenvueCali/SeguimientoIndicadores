-- The same round deadline governs both answering and handing off the potato.
create or replace function public.papa_caliente_responder(p_ced text,p_clave text,p_sala uuid,p_palabra text)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; t public.papa_caliente_turnos%rowtype; v_norm text; v_valid boolean; v_label text;
begin
 perform public._user(p_ced,p_clave);
 perform pg_advisory_xact_lock(hashtext(p_sala::text),hashtext(p_ced));
 select * into s from public.papa_caliente_salas where id=p_sala for update;
 if not found or s.estado<>'jugando' or s.jugador_actual<>p_ced then raise exception 'No es tu turno'; end if;
 select * into t from public.papa_caliente_turnos where sala_id=p_sala and ronda=s.ronda for update;
 if now()>=t.vence_en then return jsonb_build_object('valida',false,'expirado',true,'mensaje','Se agotó el tiempo. La sala está actualizando la eliminación.'); end if;
 if t.estado<>'activo' then raise exception 'Ya enviaste una palabra válida. Debes pasar la papa antes de que termine el tiempo.'; end if;
 if length(btrim(coalesce(p_palabra,'')))<2 or length(p_palabra)>50 then return jsonb_build_object('valida',false,'mensaje','Escribe una palabra de 2 a 50 caracteres.'); end if;
 v_norm:=public.papa_caliente__normaliza(p_palabra);
 if left(v_norm,1)<>public.papa_caliente__normaliza(t.letra) then return jsonb_build_object('valida',false,'mensaje','La palabra debe comenzar con la letra '||t.letra||'.'); end if;
 select nombre into v_label from public.papa_caliente_categorias where clave=t.categoria;
 select exists(select 1 from public.papa_caliente_diccionario where categoria=t.categoria and palabra_normalizada=v_norm) into v_valid;
 if not v_valid then return jsonb_build_object('valida',false,'mensaje','La palabra no aparece en el diccionario de '||coalesce(v_label,'esta categoría')||'.'); end if;
 if exists(select 1 from public.papa_caliente_respuestas where sala_id=p_sala and palabra_normalizada=v_norm) then return jsonb_build_object('valida',false,'mensaje','Esa palabra ya fue utilizada en esta partida.'); end if;
 insert into public.papa_caliente_respuestas(sala_id,turno_id,cedula,categoria,letra,palabra,palabra_normalizada)
 values(p_sala,t.id,p_ced,t.categoria,t.letra,btrim(p_palabra),v_norm);
 update public.papa_caliente_turnos set estado='respondido',respondido_en=now(),palabra=btrim(p_palabra),palabra_normalizada=v_norm where id=t.id;
 return jsonb_build_object('valida',true,'mensaje','¡Correcto! Elige a quién pasar la papa antes de que termine el tiempo.');
end;
$$;

create or replace function public.papa_caliente_estado(p_ced text,p_clave text,p_sala uuid)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; t public.papa_caliente_turnos%rowtype;
 v_next text; v_round integer; v_sec integer; v_letter text; v_cat text; v_cat_nombre text;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.papa_caliente_salas where id=p_sala for update;
 if not found or not exists(select 1 from public.papa_caliente_jugadores where sala_id=p_sala and cedula=p_ced) then raise exception 'No tienes acceso a esta sala'; end if;
 if s.estado='jugando' then
  select * into t from public.papa_caliente_turnos where sala_id=p_sala and ronda=s.ronda for update;
  if t.estado in ('activo','respondido') and now()>=t.vence_en then
   update public.papa_caliente_jugadores set estado='eliminado',eliminado_en=now() where sala_id=p_sala and cedula=t.jugador_cedula and estado='activo';
   update public.papa_caliente_turnos set estado='expirado' where id=t.id;
   if (select count(*) from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo')<=1 then
    perform public.papa_caliente__finalizar(p_sala);
   else
    select cedula into v_next from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo' order by random() limit 1;
    v_round:=s.ronda+1;
    v_sec:=coalesce(s.tiempos_snapshot[least(v_round,array_length(s.tiempos_snapshot,1))],5);
    v_letter:=substr('ABCDEFGHIJKLMNÑOPQRSTUVWXYZ',1+floor(random()*27)::integer,1);
    v_cat:=case when s.modo_aleatorio then s.categorias[1+floor(random()*array_length(s.categorias,1))::integer] else s.categorias[1+((v_round-1)%array_length(s.categorias,1))] end;
    update public.papa_caliente_salas set ronda=v_round,jugador_actual=v_next,letra=v_letter,turno_inicia_en=now(),turno_vence_en=now()+make_interval(secs=>v_sec),tiempo_actual=v_sec where id=p_sala;
    insert into public.papa_caliente_turnos(sala_id,ronda,jugador_cedula,categoria,letra,segundos,inicia_en,vence_en)
    values(p_sala,v_round,v_next,v_cat,v_letter,v_sec,now(),now()+make_interval(secs=>v_sec));
   end if;
   select * into s from public.papa_caliente_salas where id=p_sala;
  end if;
 end if;
 select * into t from public.papa_caliente_turnos where sala_id=p_sala and ronda=s.ronda;
 select nombre into v_cat_nombre from public.papa_caliente_categorias where clave=t.categoria;
 return jsonb_build_object('sala',jsonb_build_object('id',s.id,'codigo',s.codigo,'estado',s.estado,'anfitrion',s.anfitrion_cedula,'max_jugadores',s.max_jugadores,'ronda',s.ronda,'jugador_actual',s.jugador_actual,'letra',s.letra,'vence_en',s.turno_vence_en,'tiempo_actual',s.tiempo_actual,'categoria',coalesce(v_cat_nombre,t.categoria),'turno_estado',t.estado),
  'jugadores',(select coalesce(jsonb_agg(jsonb_build_object('cedula',j.cedula,'nombre',j.nombre,'estado',j.estado,'posicion',j.posicion,'listo',j.listo) order by case when j.estado='activo' then 0 else 1 end,j.unido_en),'[]'::jsonb) from public.papa_caliente_jugadores j where j.sala_id=p_sala),
  'resultados',(select coalesce(jsonb_agg(jsonb_build_object('nombre',r.nombre,'posicion',r.posicion,'puntos',r.puntos) order by r.posicion),'[]'::jsonb) from public.papa_caliente_resultados r where r.sala_id=p_sala),
  'mi_turno',(s.jugador_actual=p_ced),'respuesta_aceptada',(t.jugador_cedula=p_ced and t.estado='respondido'));
end;
$$;
