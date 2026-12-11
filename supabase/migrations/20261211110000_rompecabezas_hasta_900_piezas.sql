-- Amplía los niveles del rompecabezas a tableros cuadrados de hasta 30 x 30 (900 fichas).
-- No modifica intentos, niveles existentes, imágenes, puntos ni avances de usuarios.

ALTER TABLE public.rompecabezas_niveles
  DROP CONSTRAINT IF EXISTS rompecabezas_niveles_piezas_check;

ALTER TABLE public.rompecabezas_niveles
  ADD CONSTRAINT rompecabezas_niveles_piezas_check
  CHECK (
    piezas BETWEEN 4 AND 900
    AND floor(sqrt(piezas))::integer * floor(sqrt(piezas))::integer = piezas
  );

CREATE OR REPLACE FUNCTION public.rompecabezas_admin_nivel_guardar(
  p_admin text,
  p_id uuid,
  p_nombre text,
  p_orden integer,
  p_piezas integer,
  p_puntos integer,
  p_activa boolean DEFAULT true
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=public,extensions
AS $$
DECLARE
  v_id uuid;
BEGIN
  PERFORM public._admin(p_admin);

  IF length(btrim(coalesce(p_nombre,'')))<2 OR length(btrim(p_nombre))>70 THEN
    RAISE EXCEPTION 'El nombre debe tener entre 2 y 70 caracteres';
  END IF;
  IF p_orden IS NULL OR p_orden<1 THEN
    RAISE EXCEPTION 'El orden debe ser mayor que cero';
  END IF;
  IF p_piezas IS NULL OR p_piezas<4 OR p_piezas>900
     OR floor(sqrt(p_piezas))::integer * floor(sqrt(p_piezas))::integer<>p_piezas THEN
    RAISE EXCEPTION 'Selecciona una cantidad cuadrada de fichas entre 4 y 900';
  END IF;
  IF p_puntos IS NULL OR p_puntos<0 OR p_puntos>1000 THEN
    RAISE EXCEPTION 'Los puntos deben estar entre 0 y 1000';
  END IF;

  IF p_id IS NULL THEN
    INSERT INTO public.rompecabezas_niveles(nombre,orden,piezas,puntos,activa)
    VALUES(btrim(p_nombre),p_orden,p_piezas,p_puntos,coalesce(p_activa,true))
    RETURNING id INTO v_id;
  ELSE
    UPDATE public.rompecabezas_niveles
    SET nombre=btrim(p_nombre),orden=p_orden,piezas=p_piezas,puntos=p_puntos,
        activa=coalesce(p_activa,true),actualizado_en=now()
    WHERE id=p_id
    RETURNING id INTO v_id;
    IF v_id IS NULL THEN
      RAISE EXCEPTION 'No se encontró el nivel';
    END IF;
  END IF;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.rompecabezas_admin_nivel_guardar(text,uuid,text,integer,integer,integer,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.rompecabezas_admin_nivel_guardar(text,uuid,text,integer,integer,integer,boolean) TO anon,authenticated;
