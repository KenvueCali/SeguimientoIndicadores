-- User-visible category lookup, host-defined vocabulary, and automatic turn handoff on timeout.
create or replace function public.papa_caliente_categorias(p_ced text,p_clave text)
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
begin
 perform public._user(p_ced,p_clave);
 return coalesce((select jsonb_agg(jsonb_build_object('clave',c.clave,'nombre',c.nombre,'tipo',c.tipo) order by c.nombre)
  from public.papa_caliente_categorias c where c.activa),'[]'::jsonb);
end;
$$;

create or replace function public.papa_caliente_categoria_crear(p_ced text,p_clave text,p_sala uuid,p_nombre text,p_palabras text[])
returns jsonb language plpgsql security definer
set search_path to 'public','extensions'
as $$
declare k text:=public.papa_caliente__normaliza(p_nombre); w text; n integer:=0;
begin
 perform public._user(p_ced,p_clave);
 if length(btrim(coalesce(p_nombre,'')))<2 or length(p_nombre)>50 then raise exception 'Nombre de categoría no válido'; end if;
 if coalesce(array_length(p_palabras,1),0)<1 or array_length(p_palabras,1)>500 then raise exception 'Agrega entre 1 y 500 palabras'; end if;
 if not exists(select 1 from public.papa_caliente_salas where id=p_sala and anfitrion_cedula=p_ced and estado='lobby') then raise exception 'Solo el anfitrión puede crear categorías antes de iniciar'; end if;
 insert into public.papa_caliente_categorias(clave,nombre,tipo,creada_por) values(k,btrim(p_nombre),'personalizada',p_ced)
 on conflict(clave) do update set nombre=excluded.nombre,activa=true;
 foreach w in array p_palabras loop
  if length(btrim(w)) between 2 and 50 then
   insert into public.papa_caliente_diccionario(categoria,palabra,palabra_normalizada,creada_por)
   values(k,btrim(w),public.papa_caliente__normaliza(w),p_ced)
   on conflict(categoria,palabra_normalizada) do nothing;
   n:=n+1;
  end if;
 end loop;
 update public.papa_caliente_salas set categorias=array_append(categorias,k) where id=p_sala and not k=any(categorias);
 return jsonb_build_object('clave',k,'palabras_procesadas',n);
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
  'jugadores',(select coalesce(jsonb_agg(jsonb_build_object('cedula',j.cedula,'nombre',j.nombre,'estado',j.estado,'posicion',j.posicion) order by case when j.estado='activo' then 0 else 1 end,j.unido_en),'[]'::jsonb) from public.papa_caliente_jugadores j where j.sala_id=p_sala),
  'resultados',(select coalesce(jsonb_agg(jsonb_build_object('nombre',r.nombre,'posicion',r.posicion,'puntos',r.puntos) order by r.posicion),'[]'::jsonb) from public.papa_caliente_resultados r where r.sala_id=p_sala),
  'mi_turno',(s.jugador_actual=p_ced),'respuesta_aceptada',(t.jugador_cedula=p_ced and t.estado='respondido'));
end;
$$;

revoke all on function public.papa_caliente_categorias(text,text),public.papa_caliente_categoria_crear(text,text,uuid,text,text[]) from public;
grant execute on function public.papa_caliente_categorias(text,text),public.papa_caliente_categoria_crear(text,text,uuid,text,text[]) to anon,authenticated;
