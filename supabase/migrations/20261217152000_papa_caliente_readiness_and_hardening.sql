-- Finalize lobby readiness and keep timeouts/configuration server-authoritative.
alter table public.papa_caliente_config drop constraint if exists papa_caliente_config_max_jugadores_check;
alter table public.papa_caliente_config add constraint papa_caliente_config_max_jugadores_check check(max_jugadores>=2);
alter table public.papa_caliente_jugadores add column if not exists listo boolean not null default false;
update public.papa_caliente_jugadores j set listo=true
from public.papa_caliente_salas s where s.id=j.sala_id and s.anfitrion_cedula=j.cedula;

create or replace function public.papa_caliente_admin_guardar(p_admin text,p_max integer,p_tiempos integer[],p_premios integer[])
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
begin
 perform public._admin(p_admin);
 if p_max is null or p_max<2 then raise exception 'El máximo debe ser de al menos 2 jugadores'; end if;
 if coalesce(array_length(p_tiempos,1),0)<1 or array_length(p_tiempos,1)>20 or exists(select 1 from unnest(p_tiempos) as x(segundos) where x.segundos<3 or x.segundos>120) then raise exception 'Configura entre 1 y 20 tiempos, de 3 a 120 segundos'; end if;
 if coalesce(array_length(p_premios,1),0)<>3 or exists(select 1 from unnest(p_premios) as x(puntos) where x.puntos<0 or x.puntos>100000) then raise exception 'Configura exactamente tres premios entre 0 y 100.000 puntos'; end if;
 update public.papa_caliente_config set max_jugadores=p_max,tiempos_segundos=p_tiempos,premios=p_premios,actualizado_en=now() where id=true;
 return jsonb_build_object('guardado',true,'max_jugadores',p_max,'tiempos',p_tiempos,'premios',p_premios);
end;
$$;

create or replace function public.papa_caliente_listo(p_ced text,p_clave text,p_sala uuid,p_listo boolean)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
begin
 perform public._user(p_ced,p_clave);
 update public.papa_caliente_jugadores j set listo=coalesce(p_listo,false)
 where j.sala_id=p_sala and j.cedula=p_ced
 and exists(select 1 from public.papa_caliente_salas s where s.id=p_sala and s.estado='lobby');
 if not found then raise exception 'No puedes cambiar tu estado de preparación en esta sala'; end if;
 return jsonb_build_object('listo',coalesce(p_listo,false));
end;
$$;

create or replace function public.papa_caliente_crear_sala(p_ced text,p_clave text,p_categorias text[],p_aleatoria boolean default false)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare v_max integer; v_code text; v_id uuid; v_name text; v_cats text[];
begin
 perform public._user(p_ced,p_clave);
 select max_jugadores into v_max from public.papa_caliente_config where id=true;
 if coalesce(array_length(p_categorias,1),0)<1 then raise exception 'Selecciona al menos una categoría'; end if;
 select array_agg(clave order by clave) into v_cats from public.papa_caliente_categorias where activa and clave=any(p_categorias);
 if coalesce(array_length(v_cats,1),0)<>coalesce(array_length(p_categorias,1),0) then raise exception 'Una o más categorías no están disponibles'; end if;
 select nombre into v_name from public.usuarios where cedula=p_ced;
 loop
  v_code:=upper(substr(encode(gen_random_bytes(5),'hex'),1,6));
  exit when not exists(select 1 from public.papa_caliente_salas where codigo=v_code and estado<>'finalizada');
 end loop;
 insert into public.papa_caliente_salas(codigo,anfitrion_cedula,categorias,modo_aleatorio,max_jugadores,premios_snapshot,tiempos_snapshot)
 select v_code,p_ced,v_cats,coalesce(p_aleatoria,false),v_max,premios,tiempos_segundos from public.papa_caliente_config where id=true
 returning id into v_id;
 insert into public.papa_caliente_jugadores(sala_id,cedula,nombre,listo) values(v_id,p_ced,coalesce(v_name,p_ced),true);
 return jsonb_build_object('id',v_id,'codigo',v_code,'max_jugadores',v_max);
end;
$$;

create or replace function public.papa_caliente_iniciar(p_ced text,p_clave text,p_sala uuid)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; p record; v_letter text; v_cat text; v_sec integer;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.papa_caliente_salas where id=p_sala for update;
 if not found or s.anfitrion_cedula<>p_ced then raise exception 'Solo el anfitrión puede iniciar la partida'; end if;
 if s.estado<>'lobby' then raise exception 'La sala ya fue iniciada'; end if;
 if (select count(*) from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo')<2 then raise exception 'Se necesitan al menos dos jugadores'; end if;
 if exists(select 1 from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo' and not listo) then raise exception 'Todos los participantes deben marcar que están listos'; end if;
 select * into p from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo' order by random() limit 1;
 v_letter:=substr('ABCDEFGHIJKLMNÑOPQRSTUVWXYZ',1+floor(random()*27)::integer,1);
 v_cat:=case when s.modo_aleatorio then s.categorias[1+floor(random()*array_length(s.categorias,1))::integer] else s.categorias[1] end;
 v_sec:=s.tiempos_snapshot[1];
 update public.papa_caliente_salas set estado='jugando',letra=v_letter,ronda=1,jugador_actual=p.cedula,turno_inicia_en=now(),turno_vence_en=now()+make_interval(secs=>v_sec),tiempo_actual=v_sec where id=p_sala;
 insert into public.papa_caliente_turnos(sala_id,ronda,jugador_cedula,categoria,letra,segundos,inicia_en,vence_en)
 values(p_sala,1,p.cedula,v_cat,v_letter,v_sec,now(),now()+make_interval(secs=>v_sec));
 return jsonb_build_object('iniciada',true,'jugador_actual',p.cedula,'letra',v_letter,'categoria',v_cat,'segundos',v_sec);
end;
$$;

create or replace function public.papa_caliente_responder(p_ced text,p_clave text,p_sala uuid,p_palabra text)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; t public.papa_caliente_turnos%rowtype; v_norm text; v_valid boolean;
begin
 perform public._user(p_ced,p_clave);
 perform pg_advisory_xact_lock(hashtext(p_sala::text),hashtext(p_ced));
 select * into s from public.papa_caliente_salas where id=p_sala for update;
 if not found or s.estado<>'jugando' or s.jugador_actual<>p_ced then raise exception 'No es tu turno'; end if;
 select * into t from public.papa_caliente_turnos where sala_id=p_sala and ronda=s.ronda for update;
 if now()>=t.vence_en then return jsonb_build_object('valida',false,'expirado',true,'mensaje','Se agotó el tiempo. La sala está actualizando la eliminación.'); end if;
 if length(btrim(coalesce(p_palabra,'')))<2 or length(p_palabra)>50 then return jsonb_build_object('valida',false,'mensaje','Escribe una palabra de 2 a 50 caracteres.'); end if;
 v_norm:=public.papa_caliente__normaliza(p_palabra);
 if left(v_norm,1)<>public.papa_caliente__normaliza(t.letra) then return jsonb_build_object('valida',false,'mensaje','La palabra debe comenzar con la letra '||t.letra||'.'); end if;
 select exists(select 1 from public.papa_caliente_diccionario where categoria=t.categoria and palabra_normalizada=v_norm) into v_valid;
 if not v_valid then return jsonb_build_object('valida',false,'mensaje','La palabra no aparece en el diccionario de la categoría '||t.categoria||'.'); end if;
 if exists(select 1 from public.papa_caliente_respuestas where sala_id=p_sala and palabra_normalizada=v_norm) then return jsonb_build_object('valida',false,'mensaje','Esa palabra ya fue utilizada en esta partida.'); end if;
 insert into public.papa_caliente_respuestas(sala_id,turno_id,cedula,categoria,letra,palabra,palabra_normalizada)
 values(p_sala,t.id,p_ced,t.categoria,t.letra,btrim(p_palabra),v_norm);
 update public.papa_caliente_turnos set estado='respondido',respondido_en=now(),palabra=btrim(p_palabra),palabra_normalizada=v_norm where id=t.id;
 return jsonb_build_object('valida',true,'mensaje','¡Correcto! Elige a quién pasar la papa.');
end;
$$;

create or replace function public.papa_caliente_estado(p_ced text,p_clave text,p_sala uuid)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare s public.papa_caliente_salas%rowtype; t public.papa_caliente_turnos%rowtype;
 v_next text; v_round integer; v_sec integer; v_letter text; v_cat text;
begin
 perform public._user(p_ced,p_clave);
 select * into s from public.papa_caliente_salas where id=p_sala for update;
 if not found or not exists(select 1 from public.papa_caliente_jugadores where sala_id=p_sala and cedula=p_ced) then raise exception 'No tienes acceso a esta sala'; end if;
 if s.estado='jugando' then
  select * into t from public.papa_caliente_turnos where sala_id=p_sala and ronda=s.ronda for update;
  if t.estado='activo' and now()>=t.vence_en then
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
 return jsonb_build_object('sala',jsonb_build_object('id',s.id,'codigo',s.codigo,'estado',s.estado,'anfitrion',s.anfitrion_cedula,'max_jugadores',s.max_jugadores,'ronda',s.ronda,'jugador_actual',s.jugador_actual,'letra',s.letra,'vence_en',s.turno_vence_en,'tiempo_actual',s.tiempo_actual,'categoria',t.categoria,'turno_estado',t.estado),
  'jugadores',(select coalesce(jsonb_agg(jsonb_build_object('cedula',j.cedula,'nombre',j.nombre,'estado',j.estado,'posicion',j.posicion,'listo',j.listo) order by case when j.estado='activo' then 0 else 1 end,j.unido_en),'[]'::jsonb) from public.papa_caliente_jugadores j where j.sala_id=p_sala),
  'resultados',(select coalesce(jsonb_agg(jsonb_build_object('nombre',r.nombre,'posicion',r.posicion,'puntos',r.puntos) order by r.posicion),'[]'::jsonb) from public.papa_caliente_resultados r where r.sala_id=p_sala),
  'mi_turno',(s.jugador_actual=p_ced),'respuesta_aceptada',(t.jugador_cedula=p_ced and t.estado='respondido'));
end;
$$;

revoke all on function public.papa_caliente_listo(text,text,uuid,boolean) from public;
grant execute on function public.papa_caliente_listo(text,text,uuid,boolean) to anon,authenticated;
