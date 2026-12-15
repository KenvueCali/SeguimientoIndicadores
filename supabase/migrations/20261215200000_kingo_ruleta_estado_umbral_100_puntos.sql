-- Ruleta KINGO: permitir el giro pagado desde 100 puntos también en el estado del usuario.
-- La función ruleta_girar ya valida y descuenta 100; este estado habilita la opción en la interfaz.
DO $$
DECLARE
  v_definition text;
  v_updated text;
BEGIN
  SELECT pg_get_functiondef('public.ruleta_mi_estado(text,text)'::regprocedure)
    INTO v_definition;

  v_updated := replace(
    v_definition,
    'coalesce(puntos_disponibles,0)>=300',
    'coalesce(puntos_disponibles,0)>=100'
  );

  IF v_updated = v_definition THEN
    RAISE EXCEPTION 'No se encontró el umbral de 300 puntos esperado en ruleta_mi_estado';
  END IF;

  EXECUTE v_updated;
END;
$$;
