alter table public.papa_caliente_salas add column if not exists rondas_maximas integer not null default 10;
alter table public.papa_caliente_salas drop constraint if exists papa_caliente_salas_rondas_maximas_check;
alter table public.papa_caliente_salas add constraint papa_caliente_salas_rondas_maximas_check check (rondas_maximas between 3 and 50);
drop function if exists public.papa_caliente_crear_sala(text,text,text[],boolean);
CREATE OR REPLACE FUNCTION public.papa_caliente_crear_sala(p_ced text, p_clave text, p_categorias text[], p_aleatoria boolean DEFAULT false, p_rondas integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare v_max integer; v_code text; v_id uuid; v_name text; v_cats text[];
begin
  perform public._user(p_ced,p_clave);
  if p_rondas is null or p_rondas<3 or p_rondas>50 then
    raise exception 'La partida debe tener entre 3 y 50 rondas';
  end if;
  select max_jugadores into v_max from public.papa_caliente_config where id=true;
  if coalesce(array_length(p_categorias,1),0)<1 then raise exception 'Selecciona al menos una categoría'; end if;
  select array_agg(clave order by clave) into v_cats from public.papa_caliente_categorias
    where activa and clave=any(p_categorias)
      and (creada_por is null or creada_por='ADMIN' or creada_por=p_ced);
  if coalesce(array_length(v_cats,1),0)<>coalesce(array_length(p_categorias,1),0) then
    raise exception 'Una o más categorías no están disponibles para tu sala';
  end if;
  select nombre into v_name from public.usuarios where cedula=p_ced;
  loop
    v_code:=upper(substr(encode(gen_random_bytes(5),'hex'),1,6));
    exit when not exists(select 1 from public.papa_caliente_salas where codigo=v_code);
  end loop;
  insert into public.papa_caliente_salas(
    codigo,anfitrion_cedula,categorias,modo_aleatorio,max_jugadores,premios_snapshot,tiempos_snapshot,rondas_maximas
  )
  select v_code,p_ced,v_cats,coalesce(p_aleatoria,false),v_max,premios,tiempos_segundos,p_rondas
  from public.papa_caliente_config where id=true
  returning id into v_id;
  insert into public.papa_caliente_jugadores(sala_id,cedula,nombre,listo)
  values(v_id,p_ced,coalesce(v_name,p_ced),true);
  return jsonb_build_object('id',v_id,'codigo',v_code,'max_jugadores',v_max,'rondas_maximas',p_rondas);
end;
$function$

CREATE OR REPLACE FUNCTION public.papa_caliente_estado(p_ced text, p_clave text, p_sala uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  s public.papa_caliente_salas%rowtype;
  t public.papa_caliente_turnos%rowtype;
  v_next text;
  v_round integer;
  v_sec integer;
  v_letter text;
  v_cat text;
  v_cat_nombre text;
  v_active integer:=0;
  v_eligible integer:=0;
  v_required integer:=2;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or not exists(select 1 from public.papa_caliente_jugadores where sala_id=p_sala and cedula=p_ced) then
    raise exception 'No tienes acceso a esta sala';
  end if;
  if s.estado='jugando' then
    select * into t from public.papa_caliente_turnos where sala_id=p_sala and ronda=s.ronda for update;
    if t.estado in ('activo','respondido') and now()>=t.vence_en then
      update public.papa_caliente_jugadores set estado='eliminado',eliminado_en=now()
      where sala_id=p_sala and cedula=t.jugador_cedula and estado='activo';
      update public.papa_caliente_turnos set estado='expirado' where id=t.id;
      if (select count(*) from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo')<=1
         or s.ronda>=s.rondas_maximas then
        perform public.papa_caliente__finalizar(p_sala);
      else
        select cedula into v_next from public.papa_caliente_jugadores
        where sala_id=p_sala and estado='activo' order by random() limit 1;
        v_round:=s.ronda+1;
        v_sec:=coalesce(s.tiempos_snapshot[least(v_round,array_length(s.tiempos_snapshot,1))],5);
        v_letter:=substr('ABCDEFGHIJKLMNÑOPQRSTUVWXYZ',1+floor(random()*27)::integer,1);
        v_cat:=case when s.modo_aleatorio
          then s.categorias[1+floor(random()*array_length(s.categorias,1))::integer]
          else s.categorias[1+((v_round-1)%array_length(s.categorias,1))] end;
        update public.papa_caliente_salas set ronda=v_round,jugador_actual=v_next,letra=v_letter,
          turno_inicia_en=now(),turno_vence_en=now()+make_interval(secs=>v_sec),tiempo_actual=v_sec
        where id=p_sala;
        insert into public.papa_caliente_turnos(sala_id,ronda,jugador_cedula,categoria,letra,segundos,inicia_en,vence_en)
        values(p_sala,v_round,v_next,v_cat,v_letter,v_sec,now(),now()+make_interval(secs=>v_sec));
      end if;
      select * into s from public.papa_caliente_salas where id=p_sala;
    end if;
  end if;
  select * into t from public.papa_caliente_turnos where sala_id=p_sala and ronda=s.ronda;
  select nombre into v_cat_nombre from public.papa_caliente_categorias where clave=t.categoria;
  select count(*) into v_active from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo';
  v_eligible:=greatest(0,v_active-1);
  v_required:=greatest(2,(v_eligible/2)+1);
  return jsonb_build_object(
    'sala',jsonb_build_object('id',s.id,'codigo',s.codigo,'estado',s.estado,'anfitrion',s.anfitrion_cedula,
      'max_jugadores',s.max_jugadores,'ronda',s.ronda,'rondas_maximas',s.rondas_maximas,
      'jugador_actual',s.jugador_actual,'letra',s.letra,'vence_en',s.turno_vence_en,
      'tiempo_actual',s.tiempo_actual,'categoria',coalesce(v_cat_nombre,t.categoria),'turno_estado',t.estado),
    'jugadores',(select coalesce(jsonb_agg(jsonb_build_object('cedula',j.cedula,'nombre',j.nombre,'estado',j.estado,
      'posicion',j.posicion,'listo',j.listo,'avatar_id',coalesce(u.avatar_id,'avatar_01'))
      order by case when j.estado='activo' then 0 else 1 end,j.unido_en),'[]'::jsonb)
      from public.papa_caliente_jugadores j left join public.usuarios u on u.cedula=j.cedula where j.sala_id=p_sala),
    'resultados',(select coalesce(jsonb_agg(jsonb_build_object('nombre',r.nombre,'posicion',r.posicion,'puntos',r.puntos)
      order by r.posicion),'[]'::jsonb) from public.papa_caliente_resultados r where r.sala_id=p_sala),
    'mi_turno',(s.jugador_actual=p_ced),
    'respuesta_aceptada',(t.jugador_cedula=p_ced and t.estado='respondido'),
    'palabra_actual',case when t.estado='respondido' then jsonb_build_object(
      'palabra',t.palabra,'cedula',t.jugador_cedula,
      'nombre',(select nombre from public.papa_caliente_jugadores where sala_id=p_sala and cedula=t.jugador_cedula),
      'votos',(select count(*) from public.papa_caliente_votos_palabra where turno_id=t.id),
      'votos_requeridos',v_required,
      'mi_voto',exists(select 1 from public.papa_caliente_votos_palabra where turno_id=t.id and votante_cedula=p_ced),
      'puede_votar',(s.estado='jugando' and s.jugador_actual<>p_ced and v_active>=3 and now()<t.vence_en)
    ) else null end
  );
end;
$function$

CREATE OR REPLACE FUNCTION public.papa_caliente_pasarpapa(p_ced text, p_clave text, p_sala uuid, p_destino text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare s public.papa_caliente_salas%rowtype; t public.papa_caliente_turnos%rowtype;
  v_round integer; v_sec integer; v_letter text; v_cat text;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or s.estado<>'jugando' or s.jugador_actual<>p_ced then
    raise exception 'No puedes pasar la papa en este momento';
  end if;
  select * into t from public.papa_caliente_turnos where sala_id=p_sala and ronda=s.ronda for update;
  if t.estado<>'respondido' then raise exception 'Primero debes enviar una palabra válida'; end if;
  if now()>=t.vence_en then raise exception 'El tiempo de tu turno terminó'; end if;
  if s.ronda>=s.rondas_maximas then
    perform public.papa_caliente__finalizar(p_sala);
    return jsonb_build_object('pasada',false,'finalizada',true,'mensaje','¡Partida finalizada!');
  end if;
  if p_destino is null or not exists(
    select 1 from public.papa_caliente_jugadores
    where sala_id=p_sala and cedula=p_destino and estado='activo' and cedula<>p_ced
  ) then raise exception 'Selecciona otro jugador activo'; end if;
  v_round:=s.ronda+1;
  v_sec:=coalesce(s.tiempos_snapshot[least(v_round,array_length(s.tiempos_snapshot,1))],5);
  v_letter:=substr('ABCDEFGHIJKLMNÑOPQRSTUVWXYZ',1+floor(random()*27)::integer,1);
  v_cat:=case when s.modo_aleatorio then s.categorias[1+floor(random()*array_length(s.categorias,1))::integer]
    else s.categorias[1+((v_round-1)%array_length(s.categorias,1))] end;
  update public.papa_caliente_salas set ronda=v_round,jugador_actual=p_destino,letra=v_letter,
    turno_inicia_en=now(),turno_vence_en=now()+make_interval(secs=>v_sec),tiempo_actual=v_sec
  where id=p_sala;
  insert into public.papa_caliente_turnos(sala_id,ronda,jugador_cedula,categoria,letra,segundos,inicia_en,vence_en)
  values(p_sala,v_round,p_destino,v_cat,v_letter,v_sec,now(),now()+make_interval(secs=>v_sec));
  return jsonb_build_object('pasada',true,'jugador_actual',p_destino,'letra',v_letter,'categoria',v_cat,'segundos',v_sec);
end;
$function$

CREATE OR REPLACE FUNCTION public.papa_caliente__normaliza(p_text text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE PARALLEL SAFE
 SET search_path TO 'public'
AS $function$
  select regexp_replace(
    translate(lower(btrim(coalesce(p_text,''))), 'áéíóúü', 'aeiouu'),
    '[^a-zñ0-9]', '', 'g'
  );
$function$
