-- Retirada completa de Surf KINGO.
-- Se elimina únicamente el módulo, sus RPC, configuración y datos propios.
-- El cálculo central de Puntos KINGO vuelve a sumar solo los juegos vigentes.

CREATE OR REPLACE FUNCTION public._puntos_juegos_mes(p_ced text, p_mes text)
RETURNS bigint
LANGUAGE sql
STABLE
SET search_path TO 'public'
AS $function$
  SELECT
    coalesce((
      SELECT sum(sr.puntos)::bigint
      FROM public.sala_juegos_recompensas sr
      WHERE sr.cedula=p_ced
        AND sr.mes=p_mes
        AND NOT EXISTS (
          SELECT 1 FROM public.rompecabezas_completados rc
          WHERE rc.partida_id=sr.partida_id
        )
    ),0)
    +
    coalesce((
      SELECT sum(rc.puntos+rc.legacy_extra_puntos)::bigint
      FROM public.rompecabezas_completados rc
      WHERE rc.cedula=p_ced
        AND to_char(rc.completado_en AT TIME ZONE 'America/Bogota','YYYY-MM')=p_mes
    ),0);
$function$;

DROP FUNCTION IF EXISTS public.surf_kingo_usuario(text,text);
DROP FUNCTION IF EXISTS public.surf_kingo_iniciar_partida(text,text);
DROP FUNCTION IF EXISTS public.surf_kingo_finalizar_partida(text,text,uuid,jsonb,text);
DROP FUNCTION IF EXISTS public.surf_kingo_admin_estado(text);
DROP FUNCTION IF EXISTS public.surf_kingo_admin_guardar_config(text,jsonb);
DROP FUNCTION IF EXISTS public.surf_kingo_admin_cerrar_dia(text,date);

DROP TABLE IF EXISTS public.surf_kingo_recompensas;
DROP TABLE IF EXISTS public.surf_kingo_records;
DROP TABLE IF EXISTS public.surf_kingo_sesiones;
DROP TABLE IF EXISTS public.surf_kingo_podios_cerrados;
DROP TABLE IF EXISTS public.surf_kingo_config;
