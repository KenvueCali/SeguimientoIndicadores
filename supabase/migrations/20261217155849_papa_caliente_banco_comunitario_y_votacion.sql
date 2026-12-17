-- Papa Caliente: community word bank and player challenge voting.
create table if not exists public.papa_caliente_palabras_aprendidas (
  categoria text not null references public.papa_caliente_categorias(clave) on delete cascade,
  palabra_normalizada text not null,
  palabra text not null,
  fuente_validacion text not null default 'KINGO',
  primera_aceptacion_en timestamptz not null default now(),
  ultima_aceptacion_en timestamptz not null default now(),
  aceptada_por text,
  estado text not null default 'activa' check (estado in ('activa','retirada')),
  primary key (categoria, palabra_normalizada)
);
-- Seed the reusable bank with words already accepted in historical matches.
insert into public.papa_caliente_palabras_aprendidas(categoria,palabra_normalizada,palabra,fuente_validacion,primera_aceptacion_en,ultima_aceptacion_en,aceptada_por,estado)
select distinct on (r.categoria,r.palabra_normalizada)
  r.categoria,r.palabra_normalizada,r.palabra,r.fuente_validacion,r.creada_en,r.creada_en,r.cedula,'activa'
from public.papa_caliente_respuestas r
where r.categoria is not null and r.palabra_normalizada is not null and r.palabra_normalizada<>''
order by r.categoria,r.palabra_normalizada,r.creada_en desc
on conflict(categoria,palabra_normalizada) do update
set palabra=excluded.palabra,fuente_validacion=excluded.fuente_validacion,
    ultima_aceptacion_en=greatest(public.papa_caliente_palabras_aprendidas.ultima_aceptacion_en,excluded.ultima_aceptacion_en),
    aceptada_por=excluded.aceptada_por;

create index if not exists papa_caliente_palabras_aprendidas_estado_idx on public.papa_caliente_palabras_aprendidas(categoria, estado);
alter table public.papa_caliente_palabras_aprendidas enable row level security;
revoke all on public.papa_caliente_palabras_aprendidas from anon, authenticated;

create table if not exists public.papa_caliente_votos_palabra (
  id bigint generated always as identity primary key,
  sala_id uuid not null references public.papa_caliente_salas(id) on delete cascade,
  turno_id bigint not null references public.papa_caliente_turnos(id) on delete cascade,
  votante_cedula text not null references public.usuarios(cedula),
  jugador_reportado_cedula text not null references public.usuarios(cedula),
  creado_en timestamptz not null default now(),
  unique (turno_id, votante_cedula)
);
create index if not exists papa_caliente_votos_turno_idx on public.papa_caliente_votos_palabra(turno_id);
alter table public.papa_caliente_votos_palabra enable row level security;
revoke all on public.papa_caliente_votos_palabra from anon, authenticated;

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
  v_active integer := 0;
  v_eligible integer := 0;
  v_required integer := 2;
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
      if (select count(*) from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo')<=1 then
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
      'max_jugadores',s.max_jugadores,'ronda',s.ronda,'jugador_actual',s.jugador_actual,'letra',s.letra,
      'vence_en',s.turno_vence_en,'tiempo_actual',s.tiempo_actual,'categoria',coalesce(v_cat_nombre,t.categoria),
      'turno_estado',t.estado),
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


CREATE OR REPLACE FUNCTION public.papa_caliente_responder(p_ced text, p_clave text, p_sala uuid, p_palabra text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  s public.papa_caliente_salas%rowtype;
  t public.papa_caliente_turnos%rowtype;
  v_norm text;
  v_valid boolean := false;
  v_label text;
  v_source text := 'KINGO';
  v_lex_version text;
begin
  perform public._user(p_ced,p_clave);
  perform pg_advisory_xact_lock(hashtext(p_sala::text),hashtext(p_ced));
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or s.estado<>'jugando' or s.jugador_actual<>p_ced then raise exception 'No es tu turno'; end if;
  select * into t from public.papa_caliente_turnos where sala_id=p_sala and ronda=s.ronda for update;
  if now()>=t.vence_en then
    return jsonb_build_object('valida',false,'expirado',true,'mensaje','Se agotó el tiempo. La sala está actualizando la eliminación.');
  end if;
  if t.estado<>'activo' then raise exception 'Ya enviaste una palabra válida. Debes pasar la papa antes de que termine el tiempo.'; end if;
  if length(btrim(coalesce(p_palabra,'')))<2 or length(btrim(p_palabra))>50
     or btrim(p_palabra) !~ '^[A-Za-zÁÉÍÓÚÜÑáéíóúüñ]{2,50}$' then
    return jsonb_build_object('valida',false,'mensaje','Escribe una sola palabra válida, de 2 a 50 letras y sin espacios ni signos.');
  end if;
  v_norm:=public.papa_caliente__normaliza(p_palabra);
  if position(public.papa_caliente__normaliza(t.letra) in v_norm)=0 then
    return jsonb_build_object('valida',false,'mensaje','La palabra debe contener la letra '||t.letra||' en cualquier posición.');
  end if;
  if exists(select 1 from public.papa_caliente_respuestas where sala_id=p_sala and palabra_normalizada=v_norm) then
    return jsonb_build_object('valida',false,'mensaje','Esa palabra ya fue utilizada en esta partida.');
  end if;
  if exists(select 1 from public.papa_caliente_palabras_aprendidas
            where categoria=t.categoria and palabra_normalizada=v_norm and estado='retirada') then
    return jsonb_build_object('valida',false,'mensaje','Esta palabra fue retirada del banco comunitario tras una votación.');
  end if;
  select nombre into v_label from public.papa_caliente_categorias where clave=t.categoria;
  select exists(select 1 from public.papa_caliente_diccionario where categoria=t.categoria and palabra_normalizada=v_norm)
    into v_valid;
  if v_valid then
    v_source:='KINGO';
  else
    select exists(select 1 from public.papa_caliente_lexico_es l
      where l.palabra_normalizada=v_norm
        and exists(select 1 from public.papa_caliente_categoria_etiquetas ce
          where ce.categoria=t.categoria and ce.etiqueta=any(l.etiquetas))) into v_valid;
    if v_valid then
      v_source:='WIKCIONARIO_ES';
      select version_fuente into v_lex_version from public.papa_caliente_lexico_sync where id=true;
      insert into public.papa_caliente_diccionario(categoria,palabra,palabra_normalizada,creada_por,fuente)
      values(t.categoria,btrim(p_palabra),v_norm,'KINGO_AUTO','WIKCIONARIO_ES')
      on conflict(categoria,palabra_normalizada) do nothing;
    else
      select exists(select 1 from public.papa_caliente_palabras_aprendidas
        where categoria=t.categoria and palabra_normalizada=v_norm and estado='activa') into v_valid;
      if v_valid then v_source:='KINGO_COMUNIDAD'; end if;
    end if;
  end if;
  if not v_valid then
    return jsonb_build_object('valida',false,'mensaje','La palabra no está registrada para '||coalesce(v_label,'esta categoría')||' en el banco KINGO ni en la copia local temática de Wikcionario.');
  end if;
  insert into public.papa_caliente_palabras_aprendidas(categoria,palabra_normalizada,palabra,fuente_validacion,aceptada_por,estado)
  values(t.categoria,v_norm,btrim(p_palabra),v_source,p_ced,'activa')
  on conflict(categoria,palabra_normalizada) do update
    set palabra=excluded.palabra,fuente_validacion=excluded.fuente_validacion,
        ultima_aceptacion_en=now(),aceptada_por=excluded.aceptada_por,estado='activa';
  insert into public.papa_caliente_respuestas(
    sala_id,turno_id,cedula,categoria,letra,palabra,palabra_normalizada,fuente_validacion,version_lexico
  ) values(p_sala,t.id,p_ced,t.categoria,t.letra,btrim(p_palabra),v_norm,v_source,v_lex_version);
  update public.papa_caliente_turnos set estado='respondido',respondido_en=now(),
    palabra=btrim(p_palabra),palabra_normalizada=v_norm where id=t.id;
  return jsonb_build_object('valida',true,'fuente',v_source,
    'mensaje','¡Correcto! Palabra aceptada por '||
      case when v_source='KINGO' then 'el banco KINGO'
           when v_source='KINGO_COMUNIDAD' then 'el banco comunitario'
           else 'Wikcionario español' end||
      '. Se guardó para futuras partidas. Elige a quién pasar la papa antes de que termine el tiempo.');
end;
$function$


CREATE OR REPLACE FUNCTION public.papa_caliente_votar_palabra(p_ced text, p_clave text, p_sala uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  s public.papa_caliente_salas%rowtype;
  t public.papa_caliente_turnos%rowtype;
  v_active integer;
  v_eligible integer;
  v_required integer;
  v_votes integer;
  v_next text;
  v_round integer;
  v_sec integer;
  v_letter text;
  v_cat text;
begin
  perform public._user(p_ced,p_clave);
  select * into s from public.papa_caliente_salas where id=p_sala for update;
  if not found or s.estado<>'jugando' then raise exception 'La partida no está en curso'; end if;
  select * into t from public.papa_caliente_turnos where sala_id=p_sala and ronda=s.ronda for update;
  if t.estado<>'respondido' or now()>=t.vence_en then raise exception 'No hay una palabra disponible para votar'; end if;
  if t.jugador_cedula=p_ced then raise exception 'No puedes votar tu propia palabra'; end if;
  if not exists(select 1 from public.papa_caliente_jugadores where sala_id=p_sala and cedula=p_ced and estado='activo') then
    raise exception 'Solo los jugadores activos pueden votar';
  end if;
  select count(*) into v_active from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo';
  if v_active<3 then raise exception 'Se necesitan al menos 3 jugadores activos para impugnar una palabra'; end if;
  v_eligible:=v_active-1;
  v_required:=greatest(2,(v_eligible/2)+1);
  insert into public.papa_caliente_votos_palabra(sala_id,turno_id,votante_cedula,jugador_reportado_cedula)
  values(p_sala,t.id,p_ced,t.jugador_cedula) on conflict(turno_id,votante_cedula) do nothing;
  if not found then raise exception 'Ya registraste tu voto para esta palabra'; end if;
  select count(*) into v_votes from public.papa_caliente_votos_palabra where turno_id=t.id;
  if v_votes>=v_required then
    update public.papa_caliente_palabras_aprendidas set estado='retirada'
      where categoria=t.categoria and palabra_normalizada=t.palabra_normalizada;
    update public.papa_caliente_turnos set estado='cancelado' where id=t.id;
    update public.papa_caliente_jugadores set estado='eliminado',eliminado_en=now()
      where sala_id=p_sala and cedula=t.jugador_cedula and estado='activo';
    if (select count(*) from public.papa_caliente_jugadores where sala_id=p_sala and estado='activo')<=1 then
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
    return jsonb_build_object('registrado',true,'retirada',true,'eliminado',t.jugador_cedula,
      'votos',v_votes,'votos_requeridos',v_required,'mensaje','La mayoría impugnó la palabra. El jugador queda eliminado.');
  end if;
  return jsonb_build_object('registrado',true,'retirada',false,'votos',v_votes,
    'votos_requeridos',v_required,'mensaje','Voto registrado. Se necesita la mayoría para retirar al jugador.');
end;
$function$


revoke all on function public.papa_caliente_votar_palabra(text,text,uuid) from public;
grant execute on function public.papa_caliente_votar_palabra(text,text,uuid) to anon, authenticated;
