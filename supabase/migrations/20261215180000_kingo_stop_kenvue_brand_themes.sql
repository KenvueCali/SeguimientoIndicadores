-- STOP: ampliar tematicas Kenvue y asuntos sin cambiar la mecanica de juego.
alter table public.stop_salas drop constraint if exists stop_salas_tema_check;
alter table public.stop_salas add constraint stop_salas_tema_check check (
  tema = any (array[
    'general','futbol','comidas','musica','cine','asuntos',
    'kenvue_marca_neutrogena','kenvue_marca_listerine','kenvue_marca_johnsons','kenvue_marca_aveeno','kenvue_marca_lubriderm','kenvue_marca_bandaid','kenvue_marca_tylenol','kenvue_marca_carefree','kenvue_marca_stayfree','kenvue_marca_ob','kenvue_marca_rogaine','kenvue_marca_nicorette','kenvue_marca_zarbees',
    'kenvue_productos_neutrogena','kenvue_productos_listerine','kenvue_productos_johnsons','kenvue_productos_aveeno','kenvue_productos_lubriderm','kenvue_productos_bandaid','kenvue_productos_tylenol','kenvue_productos_carefree','kenvue_productos_stayfree','kenvue_productos_ob','kenvue_productos_rogaine','kenvue_productos_nicorette','kenvue_productos_zarbees',
    'kenvue_conocimiento_neutrogena','kenvue_conocimiento_listerine','kenvue_conocimiento_johnsons','kenvue_conocimiento_aveeno','kenvue_conocimiento_lubriderm','kenvue_conocimiento_bandaid','kenvue_conocimiento_tylenol','kenvue_conocimiento_carefree','kenvue_conocimiento_stayfree','kenvue_conocimiento_ob','kenvue_conocimiento_rogaine','kenvue_conocimiento_nicorette','kenvue_conocimiento_zarbees'
  ]::text[])
);

create or replace function public.stop_crear_sala(p_ced text,p_clave text,p_invitados text[],p_categorias text[],p_tema text)
returns jsonb language plpgsql security definer set search_path to 'public','extensions'
as $function$
declare
 cfg public.stop_config%rowtype;
 sid uuid;
 code text;
 nm text;
 cats text[];
 allowed_categories text[];
 n integer;
 theme_key text:=lower(btrim(coalesce(p_tema,'general')));
 theme_kind text;
 brand_key text;
begin
 perform public._user(p_ced,p_clave);
 if exists(select 1 from public.usuarios where cedula=p_ced and rol='creador') then
   raise exception 'El perfil creador no participa en STOP';
 end if;
 select * into cfg from public.stop_config where id=true;
 if not found then raise exception 'La configuración de STOP no está disponible'; end if;

 if theme_key='general' then
   select array_agg(value order by ord) into allowed_categories
   from jsonb_array_elements_text(cfg.categorias_disponibles) with ordinality as x(value,ord);
 elsif theme_key='futbol' then
   allowed_categories:=array['Club','Jugador','Selección','País','Estadio','Torneo','Entrenador','Posición','Equipo','Apodo'];
 elsif theme_key='comidas' then
   allowed_categories:=array['Plato','Ingrediente','Fruta','Verdura','Bebida','Postre','Comida típica','Salsa','Marca de alimentos','Utensilio'];
 elsif theme_key='musica' then
   allowed_categories:=array['Cantante','Banda','Canción','Álbum','Instrumento','Género musical','Compositor','Festival','Productor musical','Video musical'];
 elsif theme_key='cine' then
   allowed_categories:=array['Película','Actor o actriz','Director','Personaje','Saga o franquicia','Género cinematográfico','Premio','Estudio cinematográfico','Escena','Banda sonora'];
 elsif theme_key='asuntos' then
   allowed_categories:=array['Asunto','Tema','Situación','Problema','Solución','Proceso','Herramienta','Indicador','Área','Acción'];
 elsif theme_key ~ '^kenvue_(marca|productos|conocimiento)_(neutrogena|listerine|johnsons|aveeno|lubriderm|bandaid|tylenol|carefree|stayfree|ob|rogaine|nicorette|zarbees)$' then
   theme_kind:=split_part(theme_key,'_',2);
   brand_key:=split_part(theme_key,'_',3);
   if theme_kind='marca' then
     allowed_categories:=array['Marca','Producto','Línea','Categoría','Beneficio','Necesidad','Atributo','Público','Uso','Campaña'];
   elsif theme_kind='productos' then
     allowed_categories:=array['Producto','Presentación','Variante','Ingrediente','Beneficio','Necesidad','Uso','Atributo','Categoría','Marca'];
   else
     allowed_categories:=array['Beneficio','Ingrediente','Necesidad','Rutina','Atributo','Tecnología','Público','Recomendación','Categoría','Producto'];
   end if;
 else
   raise exception 'Selecciona un tema válido para STOP';
 end if;

 if exists(select 1 from unnest(coalesce(p_categorias,'{}'::text[])) x where length(btrim(x))=0 or not (btrim(x)=any(allowed_categories))) then
   raise exception 'Una o más categorías no corresponden al tema seleccionado';
 end if;
 select array_agg(q.category order by q.ord) into cats
 from (select btrim(x) as category,min(ord) as ord from unnest(coalesce(p_categorias,'{}'::text[])) with ordinality as a(x,ord) group by btrim(x)) q;
 n:=coalesce(cardinality(cats),0);
 if n<cfg.categorias_min or n>cfg.categorias_max then
   raise exception 'Selecciona entre % y % categorías disponibles',cfg.categorias_min,cfg.categorias_max;
 end if;
 if coalesce(cardinality(p_invitados),0)+1>cfg.jugadores_max then
   raise exception 'El máximo permitido es % jugadores',cfg.jugadores_max;
 end if;
 if p_ced=any(coalesce(p_invitados,'{}')) then raise exception 'No puedes invitarte a ti mismo'; end if;
 if exists(select 1 from unnest(coalesce(p_invitados,'{}')) x where not exists(select 1 from public.usuarios u where u.cedula=x)) then
   raise exception 'Una de las personas invitadas no existe';
 end if;
 select nombre into nm from public.usuarios where cedula=p_ced;
 code:=upper(substr(encode(gen_random_bytes(6),'hex'),1,6));
 insert into public.stop_salas(codigo,creador_cedula,categorias,puntos_ganador,max_jugadores,tema)
 values(code,p_ced,to_jsonb(cats),cfg.puntos_ganador,cfg.jugadores_max,theme_key) returning id into sid;
 insert into public.stop_jugadores(sala_id,cedula,nombre,invitado_por,unido,unido_en)
 values(sid,p_ced,coalesce(nm,p_ced),p_ced,true,now());
 insert into public.stop_jugadores(sala_id,cedula,nombre,invitado_por)
 select sid,u.cedula,coalesce(u.nombre,u.cedula),p_ced from public.usuarios u
 where u.cedula=any(coalesce(p_invitados,'{}')) and u.cedula<>p_ced
 on conflict(sala_id,cedula) do nothing;
 return jsonb_build_object('id',sid,'codigo',code,'tema',theme_key);
end; $function$;
revoke all on function public.stop_crear_sala(text,text,text[],text[],text) from public;
grant execute on function public.stop_crear_sala(text,text,text[],text[],text) to anon,authenticated;
