-- Retira por completo el juego Pac-Man y sus datos asociados.
-- Se conservan las migraciones históricas; esta migración limpia los objetos ya desplegados.

-- Elimina las recompensas históricas generadas exclusivamente por Pac-Man.
delete from public.ajustes_puntos_admin
where categoria = 'sala_juegos'
  and (
    creado_por = 'Pac-Man'
    or motivo ilike '%Pac-Man%'
  );

-- Elimina parámetros de ranking que solo utilizaba el juego.
delete from public.configuracion_ranking
where clave in ('pacman_meta_puntaje', 'pacman_puntos_recompensa');

-- Retira las funciones RPC del juego.
drop function if exists public.pacman_subnivel_recompensa_reclamar(text,text,text,integer,integer);
drop function if exists public.pacman_nivel_recompensa_reclamar(text,text,text,integer,integer);
drop function if exists public.pacman_recompensa_reclamar(text,text,integer);
drop function if exists public.pacman_admin_recompensa_guardar(text,integer,integer);
drop function if exists public.pacman_nivel_config_guardar(text,integer,text,text,text,integer);
drop function if exists public.pacman_admin_imagen_restaurar(text,integer);
drop function if exists public.pacman_admin_imagen_guardar(text,integer,text);
drop function if exists public.pacman_config_usuario(text,text);
drop function if exists public.pacman_admin_estado(text);

-- Borra configuraciones, imágenes y registros de recompensas del juego.
drop table if exists public.pacman_recompensas_partidas;
drop table if exists public.pacman_recompensas;
drop table if exists public.pacman_niveles_config;
drop table if exists public.pacman_personajes;

notify pgrst, 'reload schema';
