-- Reduce el costo de un giro adicional pagado de 300 a 100 puntos KINGO.
-- Mantiene intactas las reglas de giros gratuitos, giros extra y premios.
DO $$
DECLARE
  v_definition text;
BEGIN
  SELECT pg_get_functiondef('public.ruleta_girar(text,text,uuid,uuid,boolean)'::regprocedure)
    INTO v_definition;
  v_definition := replace(v_definition, '300', '100');
  EXECUTE v_definition;
END;
$$;
