-- Modo duelo independiente para Flappy Bird Kenvue.
create table if not exists public.sala_juegos_duelos (
 id uuid primary key default gen_random_uuid(),
 creador_cedula text not null references public.usuarios(cedula) on delete cascade,
 invitado_cedula text not null references public.usuarios(cedula) on delete cascade,
 estado text not null default 'pendiente' check (estado in ('pendiente','rechazada','jugando','finalizada','expirada')),
 ganador_cedula text references public.usuarios(cedula) on delete set null,
 resultado jsonb not null default '{}'::jsonb,
 creado_en timestamptz not null default now(), iniciado_en timestamptz, finalizado_en timestamptz,
 check (creador_cedula <> invitado_cedula)
);
create index if not exists sala_juegos_duelos_invitado_estado_idx on public.sala_juegos_duelos(invitado_cedula,estado,creado_en desc);
create index if not exists sala_juegos_duelos_creador_fecha_idx on public.sala_juegos_duelos(creador_cedula,creado_en desc);
alter table public.sala_juegos_duelos enable row level security;
revoke all on public.sala_juegos_duelos from anon,authenticated;

create or replace function public.sala_juegos_duelos_contactos(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path=public as $$
begin
 perform public._user(p_ced,p_clave);
 return (select coalesce(jsonb_agg(jsonb_build_object('cedula',u.cedula,'nombre',u.nombre) order by u.nombre),'[]'::jsonb)
 from public.usuarios u where u.cedula<>p_ced and coalesce(u.rol,'')<>'creador');
end; $$;

create or replace function public.sala_juegos_duelos_crear(p_ced text,p_clave text,p_invitado text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_id uuid; v_name text;
begin
 perform public._user(p_ced,p_clave);
 if p_invitado is null or p_invitado=p_ced then raise exception 'Selecciona otro jugador.'; end if;
 select nombre into v_name from public.usuarios where cedula=p_invitado and coalesce(rol,'')<>'creador';
 if v_name is null then raise exception 'El usuario invitado no está disponible.'; end if;
 if exists(select 1 from public.sala_juegos_duelos where estado in ('pendiente','jugando') and (creador_cedula=p_ced or invitado_cedula=p_ced)) then raise exception 'Ya tienes una invitación o partida multijugador activa.'; end if;
 insert into public.sala_juegos_duelos(creador_cedula,invitado_cedula) values(p_ced,p_invitado) returning id into v_id;
 return jsonb_build_object('id',v_id,'estado','pendiente','invitado',v_name);
end; $$;

create or replace function public.sala_juegos_duelos_responder(p_ced text,p_clave text,p_id uuid,p_aceptar boolean)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v public.sala_juegos_duelos%rowtype;
begin
 perform public._user(p_ced,p_clave);
 select * into v from public.sala_juegos_duelos where id=p_id and invitado_cedula=p_ced and estado='pendiente' for update;
 if v.id is null then raise exception 'La invitación ya no está disponible.'; end if;
 if p_aceptar then
  if exists(select 1 from public.sala_juegos_duelos where estado in ('pendiente','jugando') and id<>p_id and (creador_cedula=p_ced or invitado_cedula=p_ced)) then raise exception 'Ya tienes otra invitación o partida activa.'; end if;
  update public.sala_juegos_duelos set estado='jugando',iniciado_en=now() where id=p_id;
 else
  update public.sala_juegos_duelos set estado='rechazada',finalizado_en=now() where id=p_id;
 end if;
 return jsonb_build_object('id',p_id,'estado',case when p_aceptar then 'jugando' else 'rechazada' end);
end; $$;

create or replace function public.sala_juegos_duelos_estado(p_ced text,p_clave text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_inv jsonb; v_active jsonb;
begin
 perform public._user(p_ced,p_clave);
 update public.sala_juegos_duelos set estado='expirada',finalizado_en=now() where estado='pendiente' and creado_en<now()-interval '5 minutes';
 select coalesce(jsonb_agg(jsonb_build_object('id',d.id,'estado',d.estado,'creador',u.nombre,'creado_en',d.creado_en)),'[]'::jsonb)
 into v_inv from public.sala_juegos_duelos d join public.usuarios u on u.cedula=d.creador_cedula where d.invitado_cedula=p_ced and d.estado='pendiente';
 select coalesce(jsonb_agg(jsonb_build_object('id',d.id,'estado',d.estado,'creador_cedula',d.creador_cedula,'invitado_cedula',d.invitado_cedula,'creador',uc.nombre,'invitado',ui.nombre,'resultado',d.resultado,'ganador_cedula',d.ganador_cedula)),'[]'::jsonb)
 into v_active from public.sala_juegos_duelos d join public.usuarios uc on uc.cedula=d.creador_cedula join public.usuarios ui on ui.cedula=d.invitado_cedula where d.estado='jugando' and (d.creador_cedula=p_ced or d.invitado_cedula=p_ced);
 return jsonb_build_object('invitaciones',v_inv,'activas',v_active);
end; $$;

create or replace function public.sala_juegos_duelos_finalizar(p_ced text,p_clave text,p_id uuid,p_resultado jsonb)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v public.sala_juegos_duelos%rowtype; v_winner text; v_a integer; v_b integer;
begin
 perform public._user(p_ced,p_clave);
 select * into v from public.sala_juegos_duelos where id=p_id and estado='jugando' and (creador_cedula=p_ced or invitado_cedula=p_ced) for update;
 if v.id is null then raise exception 'La partida no está activa.'; end if;
 if v.creador_cedula<>p_ced then raise exception 'Solo quien creó la sala puede cerrar el resultado oficial.'; end if;
 v_a:=greatest(0,least(500,coalesce((p_resultado->>'creador_puntaje')::integer,0)));
 v_b:=greatest(0,least(500,coalesce((p_resultado->>'invitado_puntaje')::integer,0)));
 v_winner:=case when v_a>v_b then v.creador_cedula when v_b>v_a then v.invitado_cedula else null end;
 update public.sala_juegos_duelos set estado='finalizada',ganador_cedula=v_winner,resultado=jsonb_build_object('creador_puntaje',v_a,'invitado_puntaje',v_b),finalizado_en=now() where id=p_id;
 return jsonb_build_object('estado','finalizada','ganador_cedula',v_winner);
end; $$;

revoke all on function public.sala_juegos_duelos_contactos(text,text) from public;
revoke all on function public.sala_juegos_duelos_crear(text,text,text) from public;
revoke all on function public.sala_juegos_duelos_responder(text,text,uuid,boolean) from public;
revoke all on function public.sala_juegos_duelos_estado(text,text) from public;
revoke all on function public.sala_juegos_duelos_finalizar(text,text,uuid,jsonb) from public;
grant execute on function public.sala_juegos_duelos_contactos(text,text) to anon,authenticated;
grant execute on function public.sala_juegos_duelos_crear(text,text,text) to anon,authenticated;
grant execute on function public.sala_juegos_duelos_responder(text,text,uuid,boolean) to anon,authenticated;
grant execute on function public.sala_juegos_duelos_estado(text,text) to anon,authenticated;
grant execute on function public.sala_juegos_duelos_finalizar(text,text,uuid,jsonb) to anon,authenticated;