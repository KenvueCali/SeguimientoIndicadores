-- Ruleta Diaria KINGO. Requiere el esquema base de KinGo y sus funciones _admin/_user.
CREATE TABLE IF NOT EXISTS public.ruleta_config (
id boolean DEFAULT true NOT NULL,
activo boolean DEFAULT false NOT NULL,
publicada boolean DEFAULT false NOT NULL,
pausada boolean DEFAULT false NOT NULL,
pausa_motivo text,
hora_apertura time without time zone DEFAULT '08:00:00'::time without time zone NOT NULL,
hora_cierre time without time zone DEFAULT '18:00:00'::time without time zone NOT NULL,
zona_horaria text DEFAULT 'America/Bogota'::text NOT NULL,
audiencia text DEFAULT 'todos'::text NOT NULL,
equipos text[] DEFAULT '{}'::text[] NOT NULL,
max_giros_diarios smallint DEFAULT 2 NOT NULL,
version integer DEFAULT 1 NOT NULL,
actualizado_en timestamp with time zone DEFAULT now() NOT NULL,
actualizado_por text,
CONSTRAINT ruleta_config_audiencia_check CHECK ((audiencia = ANY (ARRAY['todos'::text, 'equipos'::text]))),
CONSTRAINT ruleta_config_id_check CHECK (id),
CONSTRAINT ruleta_config_max_giros_diarios_check CHECK (((max_giros_diarios >= 1) AND (max_giros_diarios <= 5))),
CONSTRAINT ruleta_config_pkey PRIMARY KEY (id)
);

CREATE TABLE IF NOT EXISTS public.ruleta_premios (
id uuid DEFAULT gen_random_uuid() NOT NULL,
nombre text NOT NULL,
descripcion text DEFAULT ''::text NOT NULL,
tipo text NOT NULL,
valor integer DEFAULT 0 NOT NULL,
probabilidad numeric(6,3) NOT NULL,
stock integer,
beneficio_nombre text,
beneficio_descripcion text,
duracion_horas integer DEFAULT 0 NOT NULL,
activo boolean DEFAULT true NOT NULL,
orden integer DEFAULT 0 NOT NULL,
creado_en timestamp with time zone DEFAULT now() NOT NULL,
actualizado_en timestamp with time zone DEFAULT now() NOT NULL,
CONSTRAINT ruleta_premios_duracion_horas_check CHECK (((duracion_horas >= 0) AND (duracion_horas <= 8760))),
CONSTRAINT ruleta_premios_probabilidad_check CHECK (((probabilidad > (0)::numeric) AND (probabilidad <= (100)::numeric))),
CONSTRAINT ruleta_premios_stock_check CHECK (((stock IS NULL) OR (stock >= 0))),
CONSTRAINT ruleta_premios_tipo_check CHECK ((tipo = ANY (ARRAY['puntos'::text, 'perder_puntos'::text, 'giro_extra'::text, 'reto'::text, 'beneficio'::text, 'perder_beneficio'::text, 'sin_premio'::text]))),
CONSTRAINT ruleta_premios_valor_check CHECK (((valor >= 0) AND (valor <= 100000))),
CONSTRAINT ruleta_premios_pkey PRIMARY KEY (id)
);

CREATE TABLE IF NOT EXISTS public.ruleta_retos_catalogo (
id uuid DEFAULT gen_random_uuid() NOT NULL,
titulo text NOT NULL,
descripcion text DEFAULT ''::text NOT NULL,
instrucciones text DEFAULT ''::text NOT NULL,
puntos_recompensa integer DEFAULT 0 NOT NULL,
duracion_horas integer DEFAULT 24 NOT NULL,
limite_asignaciones integer,
activo boolean DEFAULT true NOT NULL,
creado_en timestamp with time zone DEFAULT now() NOT NULL,
actualizado_en timestamp with time zone DEFAULT now() NOT NULL,
CONSTRAINT ruleta_retos_catalogo_duracion_horas_check CHECK (((duracion_horas >= 1) AND (duracion_horas <= 720))),
CONSTRAINT ruleta_retos_catalogo_limite_asignaciones_check CHECK (((limite_asignaciones IS NULL) OR (limite_asignaciones > 0))),
CONSTRAINT ruleta_retos_catalogo_puntos_recompensa_check CHECK (((puntos_recompensa >= 0) AND (puntos_recompensa <= 100000))),
CONSTRAINT ruleta_retos_catalogo_pkey PRIMARY KEY (id)
);

CREATE TABLE IF NOT EXISTS public.ruleta_participaciones (
id uuid DEFAULT gen_random_uuid() NOT NULL,
cedula text NOT NULL,
fecha_local date NOT NULL,
numero_giro smallint NOT NULL,
premio_id uuid,
resultado_snapshot jsonb NOT NULL,
puntos_delta integer DEFAULT 0 NOT NULL,
config_version integer NOT NULL,
idempotency_key uuid NOT NULL,
creada_en timestamp with time zone DEFAULT now() NOT NULL,
CONSTRAINT ruleta_participaciones_numero_giro_check CHECK (((numero_giro >= 1) AND (numero_giro <= 5))),
CONSTRAINT ruleta_participaciones_cedula_fkey FOREIGN KEY (cedula) REFERENCES usuarios(cedula) ON DELETE RESTRICT,
CONSTRAINT ruleta_participaciones_premio_id_fkey FOREIGN KEY (premio_id) REFERENCES ruleta_premios(id) ON DELETE SET NULL,
CONSTRAINT ruleta_participaciones_pkey PRIMARY KEY (id),
CONSTRAINT ruleta_participaciones_cedula_fecha_local_numero_giro_key UNIQUE (cedula, fecha_local, numero_giro),
CONSTRAINT ruleta_participaciones_idempotency_key_key UNIQUE (idempotency_key)
);

CREATE TABLE IF NOT EXISTS public.ruleta_retos_asignados (
id uuid DEFAULT gen_random_uuid() NOT NULL,
participacion_id uuid NOT NULL,
reto_id uuid,
cedula text NOT NULL,
titulo text NOT NULL,
descripcion text DEFAULT ''::text NOT NULL,
instrucciones text DEFAULT ''::text NOT NULL,
puntos_recompensa integer DEFAULT 0 NOT NULL,
asignado_en timestamp with time zone DEFAULT now() NOT NULL,
vence_en timestamp with time zone NOT NULL,
estado text DEFAULT 'pendiente'::text NOT NULL,
evidencia text,
feedback_admin text,
resuelto_por text,
resuelto_en timestamp with time zone,
CONSTRAINT ruleta_retos_asignados_estado_check CHECK ((estado = ANY (ARRAY['pendiente'::text, 'entregado'::text, 'aprobado'::text, 'rechazado'::text, 'vencido'::text]))),
CONSTRAINT ruleta_retos_asignados_cedula_fkey FOREIGN KEY (cedula) REFERENCES usuarios(cedula) ON DELETE RESTRICT,
CONSTRAINT ruleta_retos_asignados_participacion_id_fkey FOREIGN KEY (participacion_id) REFERENCES ruleta_participaciones(id) ON DELETE RESTRICT,
CONSTRAINT ruleta_retos_asignados_reto_id_fkey FOREIGN KEY (reto_id) REFERENCES ruleta_retos_catalogo(id) ON DELETE SET NULL,
CONSTRAINT ruleta_retos_asignados_pkey PRIMARY KEY (id),
CONSTRAINT ruleta_retos_asignados_participacion_id_key UNIQUE (participacion_id)
);

CREATE TABLE IF NOT EXISTS public.ruleta_puntos_movimientos (
id uuid DEFAULT gen_random_uuid() NOT NULL,
participacion_id uuid,
reto_asignado_id uuid,
cedula text NOT NULL,
mes text NOT NULL,
delta integer NOT NULL,
concepto text NOT NULL,
motivo text DEFAULT ''::text NOT NULL,
creado_en timestamp with time zone DEFAULT now() NOT NULL,
CONSTRAINT ruleta_puntos_movimientos_check CHECK (((participacion_id IS NOT NULL) <> (reto_asignado_id IS NOT NULL))),
CONSTRAINT ruleta_puntos_movimientos_delta_check CHECK ((delta <> 0)),
CONSTRAINT ruleta_puntos_movimientos_cedula_fkey FOREIGN KEY (cedula) REFERENCES usuarios(cedula) ON DELETE RESTRICT,
CONSTRAINT ruleta_puntos_movimientos_participacion_id_fkey FOREIGN KEY (participacion_id) REFERENCES ruleta_participaciones(id) ON DELETE RESTRICT,
CONSTRAINT ruleta_puntos_movimientos_reto_asignado_id_fkey FOREIGN KEY (reto_asignado_id) REFERENCES ruleta_retos_asignados(id) ON DELETE RESTRICT,
CONSTRAINT ruleta_puntos_movimientos_pkey PRIMARY KEY (id)
);

CREATE TABLE IF NOT EXISTS public.ruleta_beneficios_usuario (
id uuid DEFAULT gen_random_uuid() NOT NULL,
participacion_id uuid NOT NULL,
cedula text NOT NULL,
nombre text NOT NULL,
descripcion text DEFAULT ''::text NOT NULL,
estado text DEFAULT 'activo'::text NOT NULL,
concedido_en timestamp with time zone DEFAULT now() NOT NULL,
vence_en timestamp with time zone NOT NULL,
revocado_en timestamp with time zone,
CONSTRAINT ruleta_beneficios_usuario_estado_check CHECK ((estado = ANY (ARRAY['activo'::text, 'consumido'::text, 'vencido'::text, 'revocado'::text]))),
CONSTRAINT ruleta_beneficios_usuario_cedula_fkey FOREIGN KEY (cedula) REFERENCES usuarios(cedula) ON DELETE RESTRICT,
CONSTRAINT ruleta_beneficios_usuario_participacion_id_fkey FOREIGN KEY (participacion_id) REFERENCES ruleta_participaciones(id) ON DELETE RESTRICT,
CONSTRAINT ruleta_beneficios_usuario_pkey PRIMARY KEY (id)
);

INSERT INTO public.ruleta_config(id) VALUES(true) ON CONFLICT(id) DO NOTHING;
ALTER TABLE public.ruleta_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ruleta_premios ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ruleta_retos_catalogo ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ruleta_participaciones ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ruleta_retos_asignados ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ruleta_puntos_movimientos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ruleta_beneficios_usuario ENABLE ROW LEVEL SECURITY;
CREATE INDEX IF NOT EXISTS ruleta_beneficios_usuario_idx ON public.ruleta_beneficios_usuario USING btree (cedula, estado, vence_en);
CREATE INDEX IF NOT EXISTS ruleta_participaciones_fecha_idx ON public.ruleta_participaciones USING btree (fecha_local DESC, creada_en DESC);
CREATE INDEX IF NOT EXISTS ruleta_participaciones_usuario_idx ON public.ruleta_participaciones USING btree (cedula, fecha_local DESC);
CREATE INDEX IF NOT EXISTS ruleta_puntos_mov_mes_idx ON public.ruleta_puntos_movimientos USING btree (cedula, mes);
CREATE UNIQUE INDEX IF NOT EXISTS ruleta_puntos_mov_part_uq ON public.ruleta_puntos_movimientos USING btree (participacion_id) WHERE (participacion_id IS NOT NULL);
CREATE UNIQUE INDEX IF NOT EXISTS ruleta_puntos_mov_reto_uq ON public.ruleta_puntos_movimientos USING btree (reto_asignado_id) WHERE (reto_asignado_id IS NOT NULL);
CREATE INDEX IF NOT EXISTS ruleta_retos_asignados_usuario_idx ON public.ruleta_retos_asignados USING btree (cedula, estado, vence_en);
DROP FUNCTION IF EXISTS public.ruleta_girar(text,text,uuid);
CREATE OR REPLACE FUNCTION public.ruleta_puntos_mes(p_ced text, p_mes text)
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select coalesce(sum(delta),0)::bigint from public.ruleta_puntos_movimientos where cedula=p_ced and mes=p_mes; $function$
;
CREATE OR REPLACE FUNCTION public._ranking(p_mes text)
 RETURNS TABLE(cedula text, nombre text, puntos bigint)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT u.cedula,u.nombre,
    coalesce((SELECT sum(i.puntos) FROM public.registros r JOIN public.indicadores i ON i.id=r.indicador_id WHERE r.cedula=u.cedula AND r.cumplido AND to_char(r.fecha,'YYYY-MM')=p_mes),0)
    +coalesce((SELECT sum(p.puntos) FROM public.postulaciones p WHERE p.cedula=u.cedula AND p.estado='aprobada' AND p.mes=p_mes),0)
    +coalesce((SELECT sum(mi.puntos) FROM public.misiones_completadas mc JOIN public.misiones mi ON mi.id=mc.mision_id WHERE mc.cedula=u.cedula AND mc.estado='aprobada' AND to_char(mc.validada_en AT TIME ZONE 'America/Bogota','YYYY-MM')=p_mes),0)
    +public._puntos_juegos_mes(u.cedula,p_mes)
    +coalesce((SELECT sum(bf.puntos) FROM public.sala_juegos_bonos_finalizacion bf WHERE bf.cedula=u.cedula AND to_char(bf.otorgado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=p_mes),0)
    +coalesce((SELECT sum(mr.puntos) FROM public.mecanografia_recompensas mr WHERE mr.cedula=u.cedula AND mr.mes=p_mes),0)
    +coalesce((SELECT sum(ap.puntos) FROM public.ajustes_puntos_admin ap WHERE ap.cedula=u.cedula AND ap.mes=p_mes),0)
    +public.ruleta_puntos_mes(u.cedula,p_mes)
  FROM public.usuarios u
  WHERE u.rol<>'creador';
$function$
;
CREATE OR REPLACE FUNCTION public.mi_panel(p_ced text, p_clave text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  m text:=to_char(now() AT TIME ZONE 'America/Bogota','YYYY-MM');
  res json;
BEGIN
  PERFORM public._user(p_ced,p_clave);

  SELECT json_build_object(
    'nombre',(SELECT nombre FROM public.usuarios WHERE cedula=p_ced),
    'avatar_icono',(SELECT coalesce(avatar_icono,'🙂') FROM public.usuarios WHERE cedula=p_ced),
    'avatar_config',(SELECT avatar_config FROM public.usuarios WHERE cedula=p_ced),
    'mes',m,
    'rol',(SELECT rol FROM public.usuarios WHERE cedula=p_ced),
    'creadores',(SELECT coalesce(json_agg(json_build_object('cedula',c.cedula,'nombre',c.nombre,'avatar_icono',coalesce(c.avatar_icono,'🙂'),'avatar_config',c.avatar_config) ORDER BY c.nombre),'[]'::json) FROM public.usuarios c WHERE c.rol='creador'),
    'usuarios',(CASE WHEN (SELECT rol FROM public.usuarios WHERE cedula=p_ced)='creador'
      THEN (SELECT coalesce(json_agg(json_build_object('cedula',u2.cedula,'nombre',u2.nombre,'avatar_icono',coalesce(u2.avatar_icono,'🙂'),'avatar_config',u2.avatar_config) ORDER BY u2.nombre),'[]'::json) FROM public.usuarios u2 WHERE u2.rol<>'creador')
      ELSE '[]'::json END),
    'ranking',(SELECT coalesce(json_agg(json_build_object('cedula',x.cedula,'nombre',x.nombre,'puntos',x.puntos,'yo',x.cedula=p_ced,'avatar_icono',coalesce(u.avatar_icono,'🙂'),'avatar_config',u.avatar_config) ORDER BY x.puntos DESC,x.nombre),'[]'::json)
      FROM (
        SELECT u.cedula,u.nombre,
          coalesce((SELECT sum(i.puntos) FROM public.registros r JOIN public.indicadores i ON i.id=r.indicador_id WHERE r.cedula=u.cedula AND r.cumplido AND to_char(r.fecha,'YYYY-MM')=m),0)
          +coalesce((SELECT sum(p.puntos) FROM public.postulaciones p WHERE p.cedula=u.cedula AND p.estado='aprobada' AND p.mes=m),0)
          +coalesce((SELECT sum(mi.puntos) FROM public.misiones_completadas mc JOIN public.misiones mi ON mi.id=mc.mision_id WHERE mc.cedula=u.cedula AND mc.estado='aprobada' AND to_char(mc.validada_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m),0)
          +public._puntos_juegos_mes(u.cedula,m)
          +coalesce((SELECT sum(bf.puntos) FROM public.sala_juegos_bonos_finalizacion bf WHERE bf.cedula=u.cedula AND to_char(bf.otorgado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m),0)
          +coalesce((SELECT sum(mr.puntos) FROM public.mecanografia_recompensas mr WHERE mr.cedula=u.cedula AND mr.mes=m),0)
          +coalesce((SELECT sum(ap.puntos) FROM public.ajustes_puntos_admin ap WHERE ap.cedula=u.cedula AND ap.mes=m),0)
          +public.ruleta_puntos_mes(u.cedula,m) AS puntos
        FROM public.usuarios u
        WHERE u.rol<>'creador'
      ) x
      JOIN public.usuarios u ON u.cedula=x.cedula),
    'incentivos',(SELECT coalesce(json_agg(i ORDER BY i.meta),'[]'::json) FROM public.incentivos i WHERE i.mes=m AND (i.vigente_hasta IS NULL OR i.vigente_hasta>=now())),
    'incentivos_historicos',(SELECT coalesce(json_agg(json_build_object('id',i.id,'nombre',i.nombre,'premio',i.premio,'mes',i.mes,'tipo_meta',i.tipo_meta,'ganadores',w.ganadores,'fecha_ganado',w.ultima_validacion) ORDER BY i.mes DESC,i.id DESC),'[]'::json)
      FROM public.incentivos i
      JOIN LATERAL (
        SELECT json_agg(json_build_object('cedula',iv.cedula,'nombre',u.nombre,'avatar_icono',coalesce(u.avatar_icono,'🙂'),'avatar_config',u.avatar_config,'resuelta_en',iv.resuelta_en) ORDER BY u.nombre) ganadores,
          max(iv.resuelta_en) ultima_validacion
        FROM public.incentivos_validacion iv
        JOIN public.usuarios u ON u.cedula=iv.cedula
        WHERE iv.incentivo_id=i.id AND iv.estado='aprobada'
      ) w ON w.ganadores IS NOT NULL
      WHERE i.mes<>m OR (i.vigente_hasta IS NOT NULL AND i.vigente_hasta<now())),
    'indicadores',(SELECT coalesce(json_agg(json_build_object('nombre',i.nombre,'puntos',i.puntos,'dias',(SELECT count(*) FROM public.registros r WHERE r.indicador_id=i.id AND r.cedula=p_ced AND r.cumplido AND to_char(r.fecha,'YYYY-MM')=m))),'[]') FROM public.indicadores i),
    'postulaciones',(SELECT coalesce(json_agg(p ORDER BY id DESC),'[]'::json) FROM public.postulaciones p WHERE cedula=p_ced)
  ) INTO res;

  RETURN res;
END;
$function$
;
CREATE OR REPLACE FUNCTION public._detalle(m text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  base json;
  fuentes json;
  movimientos json;
BEGIN
  base:=public._detalle_base(m);

  SELECT coalesce(json_agg(json_build_object(
    'cedula',u.cedula,
    'nombre',u.nombre,
    'pts_sala_juegos',coalesce((
      SELECT sum(sr.puntos)
      FROM public.sala_juegos_recompensas sr
      WHERE sr.cedula=u.cedula AND sr.mes=m
        AND NOT EXISTS(SELECT 1 FROM public.rompecabezas_completados rc WHERE rc.partida_id=sr.partida_id)
    ),0),
    'pts_bonos_finalizacion',coalesce((SELECT sum(bf.puntos) FROM public.sala_juegos_bonos_finalizacion bf WHERE bf.cedula=u.cedula AND to_char(bf.otorgado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m),0),
    'pts_mecanografia',coalesce((SELECT sum(mr.puntos) FROM public.mecanografia_recompensas mr WHERE mr.cedula=u.cedula AND mr.mes=m),0),
    'pts_ajustes_admin',coalesce((SELECT sum(ap.puntos) FROM public.ajustes_puntos_admin ap WHERE ap.cedula=u.cedula AND ap.mes=m),0),
    'pts_ruleta',coalesce((SELECT sum(rm.delta) FROM public.ruleta_puntos_movimientos rm WHERE rm.cedula=u.cedula AND rm.mes=m),0),
    'pts_rompecabezas',coalesce((SELECT sum(rc.puntos+rc.legacy_extra_puntos) FROM public.rompecabezas_completados rc WHERE rc.cedula=u.cedula AND to_char(rc.completado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m),0)
  ) ORDER BY u.nombre),'[]'::json)
  INTO fuentes
  FROM public.usuarios u
  WHERE u.rol<>'creador';

  SELECT coalesce(json_agg(json_build_object(
    'cedula',x.cedula,'nombre',x.nombre,'fuente',x.fuente,'concepto',x.concepto,
    'puntos',x.puntos,'fecha',x.fecha,'detalle',x.detalle
  ) ORDER BY x.fecha DESC),'[]'::json)
  INTO movimientos
  FROM (
    SELECT u.cedula,u.nombre,'Indicadores'::text fuente,i.nombre::text concepto,i.puntos::int puntos,
      r.fecha::timestamptz fecha,'Cumplimiento del indicador'::text detalle
    FROM public.registros r
    JOIN public.usuarios u ON u.cedula=r.cedula
    JOIN public.indicadores i ON i.id=r.indicador_id
    WHERE r.cumplido AND to_char(r.fecha,'YYYY-MM')=m

    UNION ALL
    SELECT u.cedula,u.nombre,'Atenciones increíbles',coalesce(nullif(po.numero_caso,''),'Atención aprobada'),
      po.puntos,po.creada,coalesce(po.descripcion,'Caso aprobado')
    FROM public.postulaciones po
    JOIN public.usuarios u ON u.cedula=po.cedula
    WHERE po.estado='aprobada' AND po.mes=m

    UNION ALL
    SELECT u.cedula,u.nombre,'Misiones',coalesce(mi.titulo,mi.nombre,'Misión aprobada'),
      mi.puntos,mc.validada_en,'Validada: '||coalesce(mi.descripcion,'')
    FROM public.misiones_completadas mc
    JOIN public.usuarios u ON u.cedula=mc.cedula
    JOIN public.misiones mi ON mi.id=mc.mision_id
    WHERE mc.estado='aprobada' AND to_char(mc.validada_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m

    UNION ALL
    SELECT u.cedula,u.nombre,'Sala de juegos','Recompensa de partida',
      sr.puntos,sr.creada_en,'Partida: '||sr.partida_id::text
    FROM public.sala_juegos_recompensas sr
    JOIN public.usuarios u ON u.cedula=sr.cedula
    WHERE sr.mes=m
      AND NOT EXISTS(SELECT 1 FROM public.rompecabezas_completados rc WHERE rc.partida_id=sr.partida_id)

    UNION ALL
    SELECT u.cedula,u.nombre,'Bonos de finalización','Bono por completar mundo',
      bf.puntos,bf.otorgado_en,'Partida: '||bf.partida_id::text
    FROM public.sala_juegos_bonos_finalizacion bf
    JOIN public.usuarios u ON u.cedula=bf.cedula
    WHERE to_char(bf.otorgado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m

    UNION ALL
    SELECT u.cedula,u.nombre,'Mecanografía','Sesión '||coalesce(ms.velocidad,'registrada'),
      mr.puntos,mr.creada_en,'Velocidad: '||coalesce(ms.velocidad,'')||' · PPM: '||coalesce(ms.ppm::text,'')
    FROM public.mecanografia_recompensas mr
    JOIN public.usuarios u ON u.cedula=mr.cedula
    LEFT JOIN public.mecanografia_sesiones ms ON ms.id=mr.sesion_id
    WHERE mr.mes=m

    UNION ALL
    SELECT u.cedula,u.nombre,'Ajuste administrativo',coalesce(ap.categoria,'Ajuste manual'),
      ap.puntos,ap.creado_en,coalesce(ap.motivo,'Sin motivo registrado')||' · Registrado por: '||coalesce(ap.creado_por,'No especificado')
    FROM public.ajustes_puntos_admin ap
    JOIN public.usuarios u ON u.cedula=ap.cedula
    WHERE ap.mes=m

    UNION ALL
    SELECT u.cedula,u.nombre,'Ruleta Diaria KINGO',rm.concepto,rm.delta,rm.creado_en,rm.motivo
    FROM public.ruleta_puntos_movimientos rm JOIN public.usuarios u ON u.cedula=rm.cedula
    WHERE rm.mes=m

    UNION ALL
    SELECT u.cedula,u.nombre,'Rompecabezas','Nivel completado',
      rc.puntos+rc.legacy_extra_puntos,rc.completado_en,
      'Nivel: '||rc.nivel_id::text||' · Imagen: '||coalesce(rc.imagen_id::text,'')
        ||CASE WHEN rc.legacy_extra_puntos>0 THEN ' · Incluye protección de puntos históricos' ELSE '' END
    FROM public.rompecabezas_completados rc
    JOIN public.usuarios u ON u.cedula=rc.cedula
    WHERE to_char(rc.completado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=m
  ) x;

  RETURN jsonb_set(
    jsonb_set(base::jsonb,'{fuentes_puntos}',fuentes::jsonb,true),
    '{movimientos_puntos}',movimientos::jsonb,true
  )::json;
END;
$function$
;
CREATE OR REPLACE FUNCTION public.ruleta_admin_configurar(p_admin text, p_activo boolean, p_hora_apertura time without time zone, p_hora_cierre time without time zone, p_zona_horaria text, p_audiencia text, p_equipos text[], p_max_giros integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare c public.ruleta_config%rowtype; eqs text[];
begin
 perform public._admin(p_admin); select * into c from public.ruleta_config where id=true for update;
 if c.publicada and not c.pausada then raise exception 'Pausa la ruleta antes de modificar una jornada publicada'; end if;
 if p_hora_apertura is null or p_hora_cierre is null or p_hora_cierre<=p_hora_apertura then raise exception 'La hora de cierre debe ser posterior a la apertura'; end if;
 if p_zona_horaria is null or not exists(select 1 from pg_timezone_names where name=p_zona_horaria) then raise exception 'Zona horaria no válida'; end if;
 if p_audiencia not in ('todos','equipos') or p_max_giros not between 1 and 5 then raise exception 'Revisa participantes y máximo de giros'; end if;
 select coalesce(array_agg(distinct x),'{}'::text[]) into eqs from unnest(coalesce(p_equipos,'{}'::text[])) x where x in ('tradicional','social','general');
 if p_audiencia='equipos' and cardinality(eqs)=0 then raise exception 'Selecciona al menos un equipo'; end if;
 update public.ruleta_config set activo=coalesce(p_activo,false),hora_apertura=p_hora_apertura,hora_cierre=p_hora_cierre,zona_horaria=p_zona_horaria,
 audiencia=p_audiencia,equipos=case when p_audiencia='equipos' then eqs else '{}'::text[] end,max_giros_diarios=p_max_giros,
 actualizado_en=now(),actualizado_por='Administrador' where id=true returning * into c; return to_jsonb(c);
end; $function$
;
CREATE OR REPLACE FUNCTION public.ruleta_admin_estado(p_admin text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare c public.ruleta_config%rowtype;
begin
 perform public._admin(p_admin); select * into c from public.ruleta_config where id=true;
 return jsonb_build_object('config',to_jsonb(c),
 'premios',coalesce((select jsonb_agg(to_jsonb(p) order by p.orden,p.creado_en) from public.ruleta_premios p),'[]'::jsonb),
 'retos',coalesce((select jsonb_agg(to_jsonb(r) order by r.creado_en desc) from public.ruleta_retos_catalogo r),'[]'::jsonb),
 'historial',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'cedula',p.cedula,'nombre',u.nombre,'fecha_local',p.fecha_local,'numero_giro',p.numero_giro,'resultado',p.resultado_snapshot,'puntos_delta',p.puntos_delta,'creada_en',p.creada_en,'reto',a.titulo,'reto_estado',a.estado) order by p.creada_en desc) from (select * from public.ruleta_participaciones order by creada_en desc limit 150) p join public.usuarios u on u.cedula=p.cedula left join public.ruleta_retos_asignados a on a.participacion_id=p.id),'[]'::jsonb),
 'retos_pendientes',coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'cedula',a.cedula,'nombre',u.nombre,'titulo',a.titulo,'evidencia',a.evidencia,'vence_en',a.vence_en,'puntos_recompensa',a.puntos_recompensa,'estado',a.estado) order by a.asignado_en) from public.ruleta_retos_asignados a join public.usuarios u on u.cedula=a.cedula where a.estado='entregado'),'[]'::jsonb),
 'estadisticas',jsonb_build_object('participaciones',(select count(*) from public.ruleta_participaciones),'usuarios_participantes',(select count(distinct cedula) from public.ruleta_participaciones),'puntos_netos',coalesce((select sum(delta) from public.ruleta_puntos_movimientos),0),'premios_agotados',(select count(*) from public.ruleta_premios where activo and stock=0)));
end; $function$
;
CREATE OR REPLACE FUNCTION public.ruleta_admin_guardar_premio(p_admin text, p_id uuid, p_nombre text, p_descripcion text, p_tipo text, p_valor integer, p_probabilidad numeric, p_stock integer, p_beneficio_nombre text DEFAULT NULL::text, p_beneficio_descripcion text DEFAULT ''::text, p_duracion_horas integer DEFAULT 0, p_activo boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare c public.ruleta_config%rowtype; v public.ruleta_premios%rowtype; vid uuid;
begin
 perform public._admin(p_admin); select * into c from public.ruleta_config where id=true for update;
 if c.publicada and not c.pausada then raise exception 'Pausa la ruleta antes de editar premios'; end if;
 if length(btrim(coalesce(p_nombre,'')))<2 or length(btrim(p_nombre))>80 then raise exception 'Nombre de premio no válido'; end if;
 if p_tipo is null or p_tipo not in ('puntos','perder_puntos','giro_extra','reto','beneficio','perder_beneficio','sin_premio') then raise exception 'Tipo de premio no válido'; end if;
 if p_probabilidad is null or p_probabilidad<=0 or p_probabilidad>100 or (p_stock is not null and p_stock<0) then raise exception 'Probabilidad o disponibilidad no válida'; end if;
 if p_tipo in ('puntos','perder_puntos') and coalesce(p_valor,0) not between 1 and 100000 then raise exception 'Configura entre 1 y 100.000 puntos'; end if;
 if p_tipo='beneficio' and (length(btrim(coalesce(p_beneficio_nombre,'')))<2 or p_duracion_horas not between 1 and 8760) then raise exception 'El beneficio necesita nombre y duración válida'; end if;
 if p_id is null then
  insert into public.ruleta_premios(nombre,descripcion,tipo,valor,probabilidad,stock,beneficio_nombre,beneficio_descripcion,duracion_horas,activo,orden)
  values(btrim(p_nombre),coalesce(p_descripcion,''),p_tipo,coalesce(p_valor,0),p_probabilidad,p_stock,nullif(btrim(coalesce(p_beneficio_nombre,'')),''),coalesce(p_beneficio_descripcion,''),coalesce(p_duracion_horas,0),coalesce(p_activo,true),coalesce((select max(orden)+1 from public.ruleta_premios),1)) returning id into vid;
 else
  update public.ruleta_premios set nombre=btrim(p_nombre),descripcion=coalesce(p_descripcion,''),tipo=p_tipo,valor=coalesce(p_valor,0),probabilidad=p_probabilidad,stock=p_stock,
  beneficio_nombre=nullif(btrim(coalesce(p_beneficio_nombre,'')),''),beneficio_descripcion=coalesce(p_beneficio_descripcion,''),duracion_horas=coalesce(p_duracion_horas,0),
  activo=coalesce(p_activo,true),actualizado_en=now() where id=p_id returning id into vid;
  if vid is null then raise exception 'No se encontró el premio'; end if;
 end if;
 select * into v from public.ruleta_premios where id=vid; return to_jsonb(v);
end; $function$
;
CREATE OR REPLACE FUNCTION public.ruleta_admin_guardar_reto(p_admin text, p_id uuid, p_titulo text, p_descripcion text, p_instrucciones text, p_puntos integer, p_duracion_horas integer, p_limite_asignaciones integer, p_activo boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare c public.ruleta_config%rowtype; v public.ruleta_retos_catalogo%rowtype; vid uuid;
begin
 perform public._admin(p_admin); select * into c from public.ruleta_config where id=true for update;
 if c.publicada and not c.pausada then raise exception 'Pausa la ruleta antes de editar el catálogo'; end if;
 if length(btrim(coalesce(p_titulo,'')))<2 or length(btrim(p_titulo))>100 then raise exception 'Título del reto no válido'; end if;
 if p_puntos not between 0 and 100000 or p_duracion_horas not between 1 and 720 then raise exception 'Revisa puntos y duración del reto'; end if;
 if p_limite_asignaciones is not null and p_limite_asignaciones<1 then raise exception 'El límite debe ser positivo o vacío'; end if;
 if p_id is null then
  insert into public.ruleta_retos_catalogo(titulo,descripcion,instrucciones,puntos_recompensa,duracion_horas,limite_asignaciones,activo)
  values(btrim(p_titulo),coalesce(p_descripcion,''),coalesce(p_instrucciones,''),p_puntos,p_duracion_horas,p_limite_asignaciones,coalesce(p_activo,true)) returning id into vid;
 else
  update public.ruleta_retos_catalogo set titulo=btrim(p_titulo),descripcion=coalesce(p_descripcion,''),instrucciones=coalesce(p_instrucciones,''),
  puntos_recompensa=p_puntos,duracion_horas=p_duracion_horas,limite_asignaciones=p_limite_asignaciones,activo=coalesce(p_activo,true),actualizado_en=now() where id=p_id returning id into vid;
  if vid is null then raise exception 'No se encontró el reto'; end if;
 end if;
 select * into v from public.ruleta_retos_catalogo where id=vid; return to_jsonb(v);
end; $function$
;
CREATE OR REPLACE FUNCTION public.ruleta_admin_pausar(p_admin text, p_pausar boolean, p_motivo text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare c public.ruleta_config%rowtype; total numeric;
begin
 perform public._admin(p_admin); select * into c from public.ruleta_config where id=true for update;
 if coalesce(p_pausar,true) then update public.ruleta_config set pausada=true,pausa_motivo=left(coalesce(nullif(btrim(p_motivo),''),'Pausa administrativa'),240),actualizado_en=now() where id=true returning * into c;
 else
  select coalesce(sum(probabilidad),0) into total from public.ruleta_premios where activo;
  if not c.publicada or not c.activo or total<>100 or exists(select 1 from public.ruleta_premios where activo and stock=0) then raise exception 'No se puede reanudar: revisa publicación, probabilidades e inventario'; end if;
  if exists(select 1 from public.ruleta_premios where activo and tipo='giro_extra') and c.max_giros_diarios<2 then raise exception 'El giro adicional requiere un máximo de al menos 2'; end if;
  if exists(select 1 from public.ruleta_premios where activo and tipo='reto') and not exists(select 1 from public.ruleta_retos_catalogo r where r.activo and (r.limite_asignaciones is null or (select count(*) from public.ruleta_retos_asignados a where a.reto_id=r.id)<r.limite_asignaciones)) then raise exception 'No hay retos disponibles para reanudar'; end if;
  update public.ruleta_config set pausada=false,pausa_motivo=null,actualizado_en=now() where id=true returning * into c;
 end if; return to_jsonb(c);
end; $function$
;
CREATE OR REPLACE FUNCTION public.ruleta_admin_publicar(p_admin text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare c public.ruleta_config%rowtype; total numeric; n integer;
begin
 perform public._admin(p_admin); select * into c from public.ruleta_config where id=true for update;
 if not c.activo then raise exception 'Activa la ruleta antes de publicarla'; end if;
 select count(*),coalesce(sum(probabilidad),0) into n,total from public.ruleta_premios where activo;
 if n<2 then raise exception 'Configura al menos dos resultados activos'; end if;
 if total<>100 then raise exception 'Las probabilidades activas deben sumar exactamente 100%% (actual: %)',total; end if;
 if exists(select 1 from public.ruleta_premios where activo and stock=0) then raise exception 'Hay un premio agotado. Repón disponibilidad'; end if;
 if exists(select 1 from public.ruleta_premios where activo and tipo='giro_extra') and c.max_giros_diarios<2 then raise exception 'El giro adicional requiere al menos 2 giros máximos'; end if;
 if exists(select 1 from public.ruleta_premios where activo and tipo='reto') and not exists(select 1 from public.ruleta_retos_catalogo r where r.activo and (r.limite_asignaciones is null or (select count(*) from public.ruleta_retos_asignados a where a.reto_id=r.id)<r.limite_asignaciones)) then raise exception 'Activa al menos un reto disponible'; end if;
 if exists(select 1 from public.ruleta_premios where activo and tipo='beneficio' and (coalesce(beneficio_nombre,'')='' or duracion_horas<1)) then raise exception 'Completa los beneficios activos'; end if;
 update public.ruleta_config set publicada=true,pausada=false,pausa_motivo=null,version=version+1,actualizado_en=now(),actualizado_por='Administrador' where id=true returning * into c; return to_jsonb(c);
end; $function$
;
CREATE OR REPLACE FUNCTION public.ruleta_admin_reto_resolver(p_admin text, p_reto_asignado uuid, p_aprobar boolean, p_feedback text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare r public.ruleta_retos_asignados%rowtype; mes_actual text; zona text;
begin
 perform public._admin(p_admin); select * into r from public.ruleta_retos_asignados where id=p_reto_asignado for update;
 if r.id is null or r.estado<>'entregado' then raise exception 'El reto no existe o ya fue revisado'; end if;
 if p_aprobar and r.puntos_recompensa>0 then select zona_horaria into zona from public.ruleta_config where id=true; mes_actual:=to_char(now() at time zone coalesce(zona,'America/Bogota'),'YYYY-MM'); insert into public.ruleta_puntos_movimientos(reto_asignado_id,cedula,mes,delta,concepto,motivo) values(r.id,r.cedula,mes_actual,r.puntos_recompensa,'Reto de Ruleta Diaria KINGO',r.titulo); end if;
 update public.ruleta_retos_asignados set estado=case when p_aprobar then 'aprobado' else 'rechazado' end,feedback_admin=left(coalesce(p_feedback,''),500),resuelto_por='Administrador',resuelto_en=now() where id=r.id returning * into r; return to_jsonb(r);
end; $function$
;

CREATE OR REPLACE FUNCTION public.ruleta_girar(p_ced text, p_clave text, p_idempotency uuid, p_giro_extra_de uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare c public.ruleta_config%rowtype; ln timestamp; f date; h time; mes text; team text; n integer:=0; last_spin public.ruleta_participaciones%rowtype;
 roll numeric; pr record; idx integer; reto public.ruleta_retos_catalogo%rowtype; reto_id uuid; beneficio_id uuid; part_id uuid;
 delta integer:=0; balance bigint:=0; result_json jsonb; extra boolean:=false; paused_after boolean:=false; stock_after integer; existing public.ruleta_participaciones%rowtype;
begin
 perform public._user(p_ced,p_clave);
 if p_idempotency is null then raise exception 'Falta el identificador seguro del giro'; end if;
 if (select rol from public.usuarios where cedula=p_ced)='creador' then raise exception 'El perfil de creador no participa'; end if;
 select * into existing from public.ruleta_participaciones where idempotency_key=p_idempotency;
 if found then if existing.cedula<>p_ced then raise exception 'Identificador no válido'; end if; return jsonb_build_object('ok',true,'id',existing.id,'resultado',existing.resultado_snapshot,'puntos_delta',existing.puntos_delta,'repetido',true); end if;
 select * into c from public.ruleta_config where id=true for update;
 if not c.activo or not c.publicada then raise exception 'La ruleta no está publicada'; end if;
 if c.pausada then raise exception 'La ruleta está pausada'; end if;
 ln:=now() at time zone c.zona_horaria; f:=ln::date; h:=ln::time; mes:=to_char(ln,'YYYY-MM');
 if h<c.hora_apertura or h>=c.hora_cierre then raise exception 'La ventana de participación está cerrada'; end if;
 select equipo into team from public.usuario_equipos where cedula=p_ced;
 if c.audiencia='equipos' and not (coalesce(team,'')=any(c.equipos)) then raise exception 'Esta jornada no está habilitada para tu equipo'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_ced||':'||f::text,0));
 select count(*) into n from public.ruleta_participaciones where cedula=p_ced and fecha_local=f;
 if n>0 then
  select * into last_spin from public.ruleta_participaciones where cedula=p_ced and fecha_local=f order by numero_giro desc limit 1;
  if last_spin.resultado_snapshot->>'tipo'<>'giro_extra' or p_giro_extra_de is null or p_giro_extra_de<>last_spin.id then raise exception 'El giro adicional debe corresponder al premio del giro anterior'; end if;
 elsif p_giro_extra_de is not null then raise exception 'No tienes un giro adicional pendiente'; end if;
 if n>=c.max_giros_diarios then raise exception 'Alcanzaste el máximo de giros diarios'; end if;
 if exists(select 1 from public.ruleta_premios where activo and stock=0) then update public.ruleta_config set pausada=true,pausa_motivo='Se agotó un premio limitado',actualizado_en=now() where id=true; return jsonb_build_object('ok',false,'paused',true,'message','La ruleta se pausó porque se agotó un premio'); end if;
 select coalesce(sum(probabilidad),0) into roll from public.ruleta_premios where activo;
 if roll<>100 then update public.ruleta_config set pausada=true,pausa_motivo='Probabilidades distintas de 100%',actualizado_en=now() where id=true; return jsonb_build_object('ok',false,'paused',true,'message','La ruleta se pausó por probabilidades inválidas'); end if;
 roll:=random()*100;
 select q.* into pr from (select p.*,row_number() over(order by p.orden,p.id)::integer ord_idx,sum(p.probabilidad) over(order by p.orden,p.id) acum from public.ruleta_premios p where p.activo) q
 where roll<q.acum order by q.ord_idx limit 1;
 if pr.id is null then raise exception 'No fue posible determinar el resultado'; end if;
 idx:=pr.ord_idx;
 if pr.tipo='reto' then
  select * into reto from public.ruleta_retos_catalogo r where r.activo and (r.limite_asignaciones is null or (select count(*) from public.ruleta_retos_asignados a where a.reto_id=r.id)<r.limite_asignaciones) order by random() limit 1 for update skip locked;
  if reto.id is null then update public.ruleta_config set pausada=true,pausa_motivo='No hay retos disponibles',actualizado_en=now() where id=true; return jsonb_build_object('ok',false,'paused',true,'message','La ruleta se pausó porque no hay retos disponibles'); end if;
 end if;
 if pr.tipo='puntos' then delta:=pr.valor; elsif pr.tipo='perder_puntos' then select coalesce(puntos,0) into balance from public._ranking(mes) where cedula=p_ced; delta:=-least(pr.valor,greatest(0,coalesce(balance,0)))::integer; end if;
 result_json:=jsonb_build_object('id',pr.id,'nombre',pr.nombre,'descripcion',pr.descripcion,'tipo',pr.tipo,'valor',pr.valor,'probabilidad',pr.probabilidad,'indice',idx,'beneficio_nombre',pr.beneficio_nombre,'beneficio_descripcion',pr.beneficio_descripcion,'duracion_horas',pr.duracion_horas);
 if pr.tipo='perder_puntos' and delta=0 then result_json:=result_json||jsonb_build_object('detalle_aplicacion','No había puntos disponibles para descontar'); end if;
 insert into public.ruleta_participaciones(cedula,fecha_local,numero_giro,premio_id,resultado_snapshot,puntos_delta,config_version,idempotency_key)
 values(p_ced,f,n+1,pr.id,result_json,delta,c.version,p_idempotency) returning id into part_id;
 if delta<>0 then insert into public.ruleta_puntos_movimientos(participacion_id,cedula,mes,delta,concepto,motivo) values(part_id,p_ced,mes,delta,'Ruleta Diaria KINGO',pr.nombre); end if;
 if pr.tipo='reto' then
  insert into public.ruleta_retos_asignados(participacion_id,reto_id,cedula,titulo,descripcion,instrucciones,puntos_recompensa,vence_en)
  values(part_id,reto.id,p_ced,reto.titulo,reto.descripcion,reto.instrucciones,reto.puntos_recompensa,now()+make_interval(hours=>reto.duracion_horas)) returning id into reto_id;
  if not exists(select 1 from public.ruleta_retos_catalogo r where r.activo and (r.limite_asignaciones is null or (select count(*) from public.ruleta_retos_asignados a where a.reto_id=r.id)<r.limite_asignaciones)) then
   update public.ruleta_config set pausada=true,pausa_motivo='Se agotaron los retos disponibles',actualizado_en=now() where id=true;
   paused_after:=true;
  end if;
 elsif pr.tipo='beneficio' then
  insert into public.ruleta_beneficios_usuario(participacion_id,cedula,nombre,descripcion,vence_en) values(part_id,p_ced,coalesce(pr.beneficio_nombre,pr.nombre),coalesce(pr.beneficio_descripcion,pr.descripcion),now()+make_interval(hours=>pr.duracion_horas));
 elsif pr.tipo='perder_beneficio' then
  select id into beneficio_id from public.ruleta_beneficios_usuario where cedula=p_ced and estado='activo' and vence_en>now() order by vence_en,concedido_en limit 1 for update skip locked;
  if beneficio_id is not null then update public.ruleta_beneficios_usuario set estado='revocado',revocado_en=now() where id=beneficio_id; result_json:=result_json||jsonb_build_object('detalle_aplicacion','Se retiró un beneficio temporal activo');
  else result_json:=result_json||jsonb_build_object('detalle_aplicacion','No tenías beneficios temporales activos para retirar'); end if;
  update public.ruleta_participaciones set resultado_snapshot=result_json where id=part_id;
 end if;
 if pr.stock is not null then update public.ruleta_premios set stock=stock-1,actualizado_en=now() where id=pr.id returning stock into stock_after;
  if stock_after=0 then update public.ruleta_config set pausada=true,pausa_motivo='Se agotó el premio: '||pr.nombre,actualizado_en=now() where id=true; paused_after:=true; end if;
 end if;
 extra:=pr.tipo='giro_extra' and (n+1)<c.max_giros_diarios;
 return jsonb_build_object('ok',true,'id',part_id,'resultado',result_json,'puntos_delta',delta,'extra_spin_available',extra,'spins_used',n+1,'max_spins',c.max_giros_diarios,'paused_after_spin',paused_after,'reto_asignado_id',reto_id);
end; $function$
;

CREATE OR REPLACE FUNCTION public.ruleta_mi_estado(p_ced text, p_clave text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare c public.ruleta_config%rowtype; ln timestamp; f date; h time; team text; eligible boolean:=false; opened boolean:=false; n integer:=0; last_spin public.ruleta_participaciones%rowtype; extra boolean:=false;
begin
 perform public._user(p_ced,p_clave);
 if (select rol from public.usuarios where cedula=p_ced)='creador' then return jsonb_build_object('eligible',false,'message','El perfil de creador no participa en la ruleta'); end if;
 select * into c from public.ruleta_config where id=true; ln:=now() at time zone c.zona_horaria; f:=ln::date; h:=ln::time;
 select equipo into team from public.usuario_equipos where cedula=p_ced;
 eligible:=c.audiencia='todos' or (c.audiencia='equipos' and coalesce(team,'')=any(c.equipos));
 opened:=c.activo and c.publicada and not c.pausada and h>=c.hora_apertura and h<c.hora_cierre;
 select count(*) into n from public.ruleta_participaciones where cedula=p_ced and fecha_local=f;
 select * into last_spin from public.ruleta_participaciones where cedula=p_ced and fecha_local=f order by numero_giro desc limit 1;
 extra:=n>0 and last_spin.resultado_snapshot->>'tipo'='giro_extra' and n<c.max_giros_diarios;
 return jsonb_build_object('fecha_local',f,'zona_horaria',c.zona_horaria,'hora_apertura',c.hora_apertura,'hora_cierre',c.hora_cierre,'activo',c.activo,'publicada',c.publicada,'pausada',c.pausada,'pausa_motivo',c.pausa_motivo,
 'eligible',eligible,'open',opened,'can_spin',eligible and opened and (n=0 or extra),'spins_used',n,'max_spins',c.max_giros_diarios,'extra_spin_available',extra,
 'wheel',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'nombre',p.nombre,'descripcion',p.descripcion,'tipo',p.tipo,'probabilidad',p.probabilidad,'orden',p.orden) order by p.orden,p.id) from public.ruleta_premios p where p.activo),'[]'::jsonb),
 'spins',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'numero_giro',p.numero_giro,'resultado',p.resultado_snapshot,'puntos_delta',p.puntos_delta,'creada_en',p.creada_en) order by p.numero_giro) from public.ruleta_participaciones p where p.cedula=p_ced and p.fecha_local=f),'[]'::jsonb),
 'retos',coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'titulo',a.titulo,'descripcion',a.descripcion,'instrucciones',a.instrucciones,'puntos_recompensa',a.puntos_recompensa,'vence_en',a.vence_en,'estado',a.estado,'evidencia',a.evidencia,'feedback_admin',a.feedback_admin) order by a.asignado_en desc) from public.ruleta_retos_asignados a where a.cedula=p_ced and a.estado in ('pendiente','entregado','rechazado')),'[]'::jsonb),
 'beneficios',coalesce((select jsonb_agg(jsonb_build_object('id',b.id,'nombre',b.nombre,'descripcion',b.descripcion,'vence_en',b.vence_en) order by b.vence_en) from public.ruleta_beneficios_usuario b where b.cedula=p_ced and b.estado='activo' and b.vence_en>now()),'[]'::jsonb));
end; $function$
;
CREATE OR REPLACE FUNCTION public.ruleta_reto_entregar(p_ced text, p_clave text, p_reto_asignado uuid, p_evidencia text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare r public.ruleta_retos_asignados%rowtype;
begin
 perform public._user(p_ced,p_clave);
 if length(btrim(coalesce(p_evidencia,'')))<3 or length(p_evidencia)>2000 then raise exception 'La evidencia debe tener entre 3 y 2.000 caracteres'; end if;
 select * into r from public.ruleta_retos_asignados where id=p_reto_asignado and cedula=p_ced for update;
 if r.id is null then raise exception 'No se encontró el reto'; end if;
 if r.estado not in ('pendiente','rechazado') then raise exception 'Este reto ya fue enviado o resuelto'; end if;
 if r.vence_en<now() then raise exception 'El plazo del reto terminó'; end if;
 update public.ruleta_retos_asignados set estado='entregado',evidencia=btrim(p_evidencia),feedback_admin=null where id=r.id returning * into r; return to_jsonb(r);
end; $function$
;
REVOKE ALL ON FUNCTION public.ruleta_puntos_mes(text,text) FROM PUBLIC, anon, authenticated;
