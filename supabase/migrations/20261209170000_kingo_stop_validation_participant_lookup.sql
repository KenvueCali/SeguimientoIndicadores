-- STOP: no descartar respuestas existentes solo porque el participante figure temporalmente como no unido.
-- La revisión individual ya permite validar respuestas por existencia de respuesta;
-- el lote debe aplicar el mismo criterio y comprobar únicamente que el autor pertenece a la sala.

DO $$
DECLARE
  v_definition text;
  v_old text := 'join public.stop_jugadores j on j.sala_id=r.sala_id and j.cedula=r.cedula and j.unido';
  v_new text := 'join public.stop_jugadores j on j.sala_id=r.sala_id and j.cedula=r.cedula';
BEGIN
  SELECT pg_get_functiondef('public.stop_votar_lote(text,text,uuid,jsonb)'::regprocedure)
    INTO v_definition;

  IF position(v_old in v_definition) = 0 THEN
    RAISE EXCEPTION 'No se encontró el filtro de participante unido esperado en stop_votar_lote';
  END IF;

  v_definition := replace(v_definition, v_old, v_new);
  EXECUTE v_definition;
END;
$$;
