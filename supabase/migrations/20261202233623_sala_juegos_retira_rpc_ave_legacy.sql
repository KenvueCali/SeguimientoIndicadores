-- Retira la firma anterior del RPC de imágenes, que no recibía nivel de desbloqueo.
drop function if exists public.sala_juegos_admin_ave_guardar(text,uuid,text,text,boolean);
notify pgrst,'reload schema';
