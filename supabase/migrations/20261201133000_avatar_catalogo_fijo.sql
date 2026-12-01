-- Fixed avatar catalog (15 immutable SVG characters)
ALTER TABLE public.usuarios
  ADD COLUMN IF NOT EXISTS avatar_id text NOT NULL DEFAULT 'avatar_01';

ALTER TABLE public.usuarios
  DROP CONSTRAINT IF EXISTS usuarios_avatar_id_check;
ALTER TABLE public.usuarios
  ADD CONSTRAINT usuarios_avatar_id_check
  CHECK (avatar_id ~ '^avatar_(0[1-9]|1[0-5])$');

CREATE OR REPLACE FUNCTION public.guardar_avatar_usuario(p_ced text, p_clave text, p_avatar_id text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
BEGIN
  PERFORM public._user(p_ced, p_clave);
  IF p_avatar_id IS NULL OR p_avatar_id !~ '^avatar_(0[1-9]|1[0-5])$' THEN
    RAISE EXCEPTION 'Avatar no válido';
  END IF;
  UPDATE public.usuarios SET avatar_id = p_avatar_id WHERE cedula = p_ced;
END;
$function$;

CREATE OR REPLACE FUNCTION public.mi_avatar_catalogo(p_ced text, p_clave text)
RETURNS json LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
BEGIN
  PERFORM public._user(p_ced, p_clave);
  RETURN COALESCE((SELECT json_agg(json_build_object('cedula', cedula, 'avatar_id', avatar_id))
    FROM public.usuarios), '[]'::json);
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_avatar_catalogo(p_admin text)
RETURNS json LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
BEGIN
  PERFORM public._admin(p_admin);
  RETURN COALESCE((SELECT json_agg(json_build_object('cedula', cedula, 'avatar_id', avatar_id))
    FROM public.usuarios), '[]'::json);
END;
$function$;

REVOKE ALL ON FUNCTION public.guardar_avatar_usuario(text,text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.mi_avatar_catalogo(text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_avatar_catalogo(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.guardar_avatar_usuario(text,text,text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mi_avatar_catalogo(text,text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_avatar_catalogo(text) TO anon, authenticated;