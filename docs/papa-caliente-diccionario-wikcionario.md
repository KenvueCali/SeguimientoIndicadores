# Sincronización del diccionario de Papa Caliente

Papa Caliente consulta exclusivamente su copia local de Wikcionario durante las partidas. No realiza peticiones externas al validar una respuesta.

## 1. Preparar el conjunto español

1. Descarga el conjunto JSONL desde [Kaikki · datos originales de Wikcionario español](https://kaikki.org/eswiktionary/rawdata.html). La página ofrece JSONL (aprox. 1,2 GB) y una versión comprimida GZ (aprox. 99 MB); el conjunto se actualiza regularmente.
2. Si descargaste GZ, descomprímelo antes de ejecutar el conversor.
3. Conserva junto al archivo los avisos de atribución y licencia que acompañan al conjunto (Wiktionary se distribuye bajo CC BY-SA y GFDL).
4. Ejecuta desde la raíz del repositorio:

```bash
node scripts/preparar-wikcionario-es.mjs entrada-wikcionario-es.jsonl papa-caliente-wikcionario-es.jsonl
```

El conversor conserva las entradas españolas, las formas flexivas disponibles y sus etiquetas de categoría. El resultado contiene una línea JSON por palabra:

```json
{"palabra":"mariposa","etiquetas":["es:animales","es:insectos"]}
```

Las etiquetas reales dependen del conjunto de origen; no se deben inventar ni sustituir por etiquetas genéricas.

## 2. Importar la copia local

1. Abre Administración → Juegos → Papa Caliente → Diccionario inteligente.
2. Indica la versión o fecha del conjunto descargado.
3. Selecciona el JSONL convertido y pulsa **Importar / sincronizar copia local**.
4. Espera a que termine la carga por lotes. La pantalla muestra el total importado y la versión sincronizada.

La importación se realiza en lotes de hasta 5.000 palabras y no requiere que las partidas tengan conexión con Wikcionario.

## 3. Asociar etiquetas a categorías KINGO

En **Clasificación temática**, introduce para cada categoría las etiquetas exactas que aparecen en el conjunto importado, separadas por coma. Ejemplo: para Animales podrían asociarse etiquetas taxonómicas del dump como zoología, insectos, aves o mamíferos, siempre que esas etiquetas existan realmente en el archivo.

Una palabra nueva solo se acepta cuando:
- existe en el banco propio de KINGO para esa categoría; o
- existe en la copia local de Wikcionario y comparte al menos una etiqueta vinculada a la categoría.

El administrador configura etiquetas temáticas, no aprueba respuestas individuales.

## 4. Reglas de integridad

- El servidor hace la validación definitiva.
- La letra puede aparecer en cualquier posición.
- Se conservan tildes normalizadas para búsquedas, pero Ñ y N son distintas.
- No se aceptan palabras repetidas en la misma partida.
- Las palabras aceptadas desde Wikcionario se incorporan al banco KINGO de esa categoría con fuente `WIKCIONARIO_ES`.
- Las partidas no consultan servicios externos; la caída de internet no afecta la validación contra la copia local.

## Estado inicial

La migración crea las tablas y funciones, pero la tabla local comienza vacía. El fallback general solo queda habilitado después de importar el primer conjunto y configurar las etiquetas temáticas. Hasta entonces, el banco existente de KINGO continúa funcionando con prioridad.
