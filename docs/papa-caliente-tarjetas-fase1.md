# Papa Caliente — Fase 1: auditoría técnica y diseño del inventario de tarjetas

**Estado:** fase 1 desplegada: catálogo, inventario privado, reparto inicial/por ronda e interfaz de mano. Los efectos de uso de tarjetas y la circulación secuencial pertenecen a la fase 2.  
**Rama:** `feature/papa-caliente-tarjetas-fase1`  
**Base auditada:** `main` en `cd6ff5210b7ba4f0aa31d0858864bbfeab4ca84e`.

## Alcance y límites de esta fase

- Se creó una rama independiente desde `main`.
- Se inspeccionaron el módulo `papa-caliente.js`, las RPC principales, el esquema actual, constraints y RLS.
- La migración de fase 1 fue aplicada al proyecto Supabase de producción y verificada: 18 tarjetas, pesos 100, tres tablas, dos RPC y trigger presentes.
- `index.html` incorpora la nueva versión cache-busted de `papa-caliente.js`; el cambio se integra a `main` mediante este PR.
- Las salas nuevas mantienen las tarjetas desactivadas por defecto. El anfitrión puede activarlas en la sala de espera.\n- Los efectos de las 18 tarjetas todavía no se pueden usar; esta entrega cubre catálogo, inventario, reparto y visualización privada.

## Hallazgos confirmados

### Código cliente

- `papa-caliente.js` es un módulo independiente y consume RPC mediante `window.rpc`.
- La identidad se valida con el mecanismo propio de KINGO: `p_ced` y `p_clave`; no debe sustituirse por Supabase Auth.
- Las acciones actuales de sala son `papa_caliente_crear_sala`, `papa_caliente_iniciar`, `papa_caliente_estado`, `papa_caliente_responder`, `papa_caliente_pasarpapa` y otras RPC auxiliares.
- El cliente no debe decidir reparto, propiedad, elegibilidad ni efecto de una tarjeta. Solo presenta el inventario privado y solicita la acción.

### Base de datos existente

Tablas relevantes inspeccionadas:

- `papa_caliente_salas`: configuración y reloj global de la partida.
- `papa_caliente_jugadores`: jugadores, estado, posición y puntos.
- `papa_caliente_turnos`: participaciones, intentos, vencimientos y puntuación.
- `papa_caliente_respuestas`: respuestas aceptadas.
- `papa_caliente_resultados`: resultado final y premios.

La tabla de jugadores ya tiene `posicion`, pero el motor actual no la usa como secuencia de circulación.

### Hallazgo crítico del motor

`papa_caliente__avanzar` selecciona al siguiente jugador mediante `ORDER BY random()`. Al iniciar partida también elige un jugador aleatorio, pero no persiste una secuencia de turnos. Por tanto, Reverso, Intercambio y Revolución no pueden implementarse correctamente como simples efectos visuales: requieren que el servidor mantenga y actualice una secuencia real.

Además, la función actual finaliza la partida cuando el conteo de jugadores activos es menor o igual a uno. Para cumplir la regla aprobada de Eliminación por tarjeta, habrá que distinguir:
- eliminación ordinaria por explosión/tiempo, que conserva el comportamiento actual;
- eliminación temporal por tarjeta, que excluye al jugador hasta la siguiente ronda;
- caso de un solo jugador activo por tarjetas: no finalizar anticipadamente; conservar la papa y dejar correr el reloj global hasta su vencimiento.

Este cambio debe probarse como parte de la integración de efectos, no introducirse de forma aislada en producción.

### Seguridad actual

Las tablas principales tienen RLS habilitado y no tienen políticas directas. Las operaciones existentes pasan por funciones `SECURITY DEFINER` con `search_path` fijado y validación de credenciales KINGO en las RPC de usuario. Las nuevas tablas deben conservar el mismo patrón: RLS activado, sin acceso directo desde el cliente y operaciones mediante RPC autenticadas con `_user(p_ced,p_clave)`. Cada función privilegiada nueva deberá fijar `search_path`, validar sala/participante/estado y restringir explícitamente EXECUTE.

## Diseño de inventario y reparto

### Catálogo

18 tarjetas aprobadas, conservando estas claves estables:

| Clave | Tarjeta | Categoría | Peso inicial |
|---|---|---:|---:|
| tiempo_extra | Tiempo extra | defensiva | 8 |
| pasar_turno | Pasar turno | estratégica | 7 |
| reverso | Reverso | estratégica | 4 |
| eliminacion | Eliminación | ofensiva | 4 |
| escudo | Escudo | defensiva | 7 |
| congelar_reloj | Congelar reloj | defensiva | 5 |
| a_toda_velocidad | A toda velocidad | ofensiva | 8 |
| intercambio | Intercambio | estratégica | 4 |
| segunda_oportunidad | Segunda oportunidad | defensiva | 5 |
| azar | Azar | estratégica | 6 |
| reflejo | Reflejo | defensiva | 4 |
| robo_de_carta | Robo de carta | ofensiva | 7 |
| salvavidas | Salvavidas | defensiva | 6 |
| doble_recompensa | Doble recompensa | estratégica | 4 |
| invisibilidad | Invisibilidad | defensiva | 5 |
| revolucion | Revolución | estratégica | 4 |
| regalo_sorpresa | Regalo sorpresa | estratégica | 6 |
| silencio | Silencio | ofensiva | 6 |

Los pesos suman 100. La distribución por grupo queda defensivas 40%, estratégicas 35% y ofensivas 25%. Si una tarjeta está desactivada para una sala, el reparto debe renormalizar los pesos de las tarjetas habilitadas; si no queda ninguna elegible, no se reparte.

### Inventario por jugador

Cada registro de inventario debe incluir como mínimo:
- identificador UUID;
- sala y jugador propietario;
- clave de catálogo;
- origen (`inicial`, `ronda`, `regalo`, `robo`);
- ronda de asignación;
- estado (`disponible`, `usada`, `transferida`, `expirada`);
- timestamps de asignación y uso.

La propiedad siempre se determina en servidor. El cliente solo recibe sus propias tarjetas disponibles/usadas; nunca debe recibir la mano de otros participantes.

### Reglas de reparto aprobadas

- Máximo de 3 cartas por jugador.
- Reparto inicial aleatorio de hasta 3 cartas por jugador al iniciar.
- Reparto de 1 carta aleatoria por jugador activo al comienzo de cada ronda, solo si tiene espacio.
- Las cartas no usadas se conservan entre rondas.
- Los pesos se normalizan sobre el catálogo activo permitido por la sala.
- El reparto debe ser transaccional y protegido contra concurrencia; una misma ronda no puede generar dos repartos por refrescos, llamadas simultáneas o reintentos.

### Configuración de sala

La configuración objetivo por sala debe guardar:
- si el sistema de tarjetas está habilitado;
- claves de tarjetas habilitadas;
- pesos configurados;
- tope de mano (máximo 3, no editable en esta fase);
- política de reparto inicial y por ronda.

En esta primera implementación solo se expone el interruptor general de tarjetas; el catálogo completo usa sus pesos predeterminados. La selección individual y los pesos personalizados quedan pendientes.

No se cambia el comportamiento de salas existentes. Si el sistema no está habilitado, el juego debe seguir funcionando exactamente como hoy.

## Modelo de datos propuesto

1. `papa_caliente_tarjetas_catalogo`: catálogo, grupo, descripción, peso predeterminado y estado global.
2. `papa_caliente_tarjetas_inventario`: una fila por carta poseída, con propietario, origen, estado y ronda.
3. `papa_caliente_tarjetas_eventos`: auditoría append-only de repartos y movimientos del inventario.

Los efectos activos se separarán en una tabla posterior de la fase de efectos; no se mezclarán con inventario ni se aplicarán en esta primera entrega.

Los cambios a `papa_caliente_salas` deben ser aditivos y compatibles. Antes de escribir la migración se debe verificar de nuevo el estado de constraints, índices, permisos y firma de RPC desde la rama que se vaya a probar. No se deben renombrar ni eliminar RPC existentes.

## Secuencia de implementación

1. Crear migración versionada y catálogo de 18 tarjetas.
2. Crear inventario y bitácora, con RLS y permisos cerrados.
3. Crear RPC transaccionales para reparto inicial y por ronda, autenticadas con KINGO.
4. Exponer el inventario propio mediante una RPC separada y autenticada, sin ampliar la respuesta compartida de estado.
5. Añadir UI de mano privada, sin botón de uso de efectos todavía.
6. Añadir pruebas de reparto, tope 3, conservación de cartas, no duplicación, aislamiento entre jugadores y compatibilidad con salas sin tarjetas.
7. Revisar el diff y abrir PR de revisión. No mergear ni aplicar a producción sin aprobación posterior.

## Criterios de aceptación de esta entrega

- Ningún jugador recibe más de 3 cartas.
- Cada jugador recibe hasta 3 cartas iniciales, solo si el sistema está habilitado.
- Cada jugador activo recibe como máximo 1 carta por ronda y solo si tiene espacio.
- Las cartas no usadas permanecen en el inventario.
- Dos refrescos o solicitudes concurrentes no duplican reparto.
- Un jugador no puede consultar el inventario de otro.
- No se activa ningún efecto de tarjeta en esta entrega.
- Las partidas sin tarjetas mantienen el comportamiento anterior.
- No se alteran puntos, reloj, secuencia de turnos ni reglas de eliminación en esta primera entrega.


## Implementación realizada en esta rama

### Migración aplicada y verificada en producción

La migración añade:
- `tarjetas_habilitadas` y `tarjetas_config` a salas, con tarjetas desactivadas por defecto.
- Catálogo de 18 tarjetas con pesos iniciales aprobados.
- Inventario con FK al jugador de la sala, estado y origen.
- Bitácora de repartos.
- RLS activado y acceso directo revocado a `anon`, `authenticated` y `public`.
- RPC autenticadas con `public._user(p_ced,p_clave)` para configurar la sala y consultar el inventario propio.
- Trigger de base de datos que reparte hasta 3 cartas iniciales al comenzar y 1 al comenzar cada ronda posterior, solo a jugadores activos y con espacio.
- Selección ponderada sin repetir la misma tarjeta dentro de un reparto individual. Las cartas usadas no ocupan espacio de mano; las disponibles sí.

La idempotencia se protege con bloqueo transaccional por sala/jugador y un índice único de eventos por tipo y ronda. El trigger forma parte de la misma transacción que el cambio de estado/ronda: si el inicio o avance revierte, el reparto también revierte.

### Interfaz incorporada

- El anfitrión puede activar/desactivar el sistema desde la sala de espera.
- Las tarjetas se muestran únicamente al propietario mediante una RPC autenticada.
- Se muestra el máximo de 3 disponibles, con descripción y grupo.
- No existe todavía acción para jugar una tarjeta; los botones/efectos se incorporarán después de probar el reparto.

### Alcance pendiente de fase 2

1. Implementar los efectos funcionales de las 18 tarjetas con validación exclusiva en servidor.
2. Incorporar la secuencia de circulación aprobada y la regla de esperar cuando solo quede un jugador activo por tarjetas.
3. Integrar eliminación temporal hasta la ronda final, pasar turno con selección del anfitrión/jugador según reglas aprobadas y los efectos defensivos/ofensivos.
4. Añadir pruebas automatizadas de integración, concurrencia, aislamiento y regresión del motor de rondas.
5. No activar botones de uso hasta que cada efecto esté implementado y probado.
