# Papa Caliente KINGO — Implementación de las 18 tarjetas

## Alcance

Completar los efectos de las 18 tarjetas del catálogo. La interfaz nunca debe permitir activar una tarjeta cuyo efecto de servidor no esté conectado. Cada activación debe ser transaccional, idempotente frente a doble clic/concurrencia, validada por el servidor y registrada en `papa_caliente_tarjetas_eventos`.

## Reglas globales confirmadas

- Cada jugador recibe hasta 3 tarjetas iniciales y conserva las no usadas.
- Se reparte una tarjeta por jugador activo al inicio de cada ronda, si tiene espacio.
- Máximo 3 tarjetas disponibles en mano.
- Máximo una tarjeta activada por jugador y ronda.
- Las tarjetas solo se activan cuando el jugador tiene la papa y su participación está vigente, salvo que el efecto sea una protección pasiva que se activa al jugarla durante ese turno.
- El reloj global de ronda y el reloj individual son independientes.
- Tiempo extra acumula como máximo 60 segundos por ronda.
- Eliminación solo excluye al objetivo de la ronda actual; regresa en la siguiente.
- Pasar turno requiere que quien activa elija un objetivo activo; no reinicia el reloj global.
- Circulación ordinaria secuencial. Reverso invierte el sentido. Revolución crea una secuencia aleatoria.
- Si los efectos dejan un solo jugador elegible, la partida espera con la papa y deja correr el reloj global; no finaliza anticipadamente.
- El pase aleatorio tras dos intentos incorrectos sigue siendo independiente de la tarjeta Pasar turno y elige el destinatario el servidor.

## Efectos aprobados

| Clave | Efecto |
|---|---|
| `tiempo_extra` | Añade hasta 60 segundos acumulados al reloj global de la ronda. |
| `pasar_turno` | Quien activa elige otro jugador activo; recibe la papa sin reiniciar el reloj global. |
| `reverso` | Invierte el sentido de la secuencia de circulación. |
| `eliminacion` | Excluye al objetivo durante la ronda actual; vuelve a ser elegible en la siguiente. |
| `escudo` | Bloquea un ataque dirigido contra quien la activa. Se consume al bloquearlo. |
| `congelar_reloj` | Pausa los relojes global e individual durante 15 segundos. |
| `a_toda_velocidad` | Reduce en 10 segundos el siguiente tiempo individual elegible, sin bajar de 1 segundo. |
| `intercambio` | Intercambia las posiciones de circulación de quien activa y el objetivo elegido. |
| `segunda_oportunidad` | Permite un intento adicional después de dos respuestas incorrectas en la participación vigente. |
| `azar` | Ejecuta en servidor un efecto sorpresa aleatorio entre los efectos compatibles y no destructivos. |
| `reflejo` | Devuelve al atacante el siguiente ataque dirigido permitido; nunca genera cadenas o ciclos. |
| `robo_de_carta` | Toma una tarjeta disponible aleatoria del objetivo elegido, respetando el máximo de 3 cartas en mano. |
| `salvavidas` | Evita una eliminación por explosión una vez; no bloquea ataques dirigidos. |
| `doble_recompensa` | Duplica los puntos internos de la próxima participación válida; no duplica puntos KINGO finales. |
| `invisibilidad` | Impide recibir ataques dirigidos durante 30 segundos. |
| `revolucion` | Genera una nueva secuencia aleatoria de circulación. |
| `regalo_sorpresa` | Entrega una tarjeta adicional aleatoria si hay espacio en la mano. |
| `silencio` | Impide que el objetivo use tarjetas durante su siguiente turno. |

## Requisitos de implementación del servidor

1. Añadir almacenamiento explícito y con expiración para protecciones, efectos temporales y modificadores de la siguiente participación. No inferir efectos activos desde eventos históricos.
2. Bloquear la fila de sala y las filas de inventario/efecto pertinentes durante cada activación.
3. Validar objetivo activo, elegibilidad en la ronda, propiedad de tarjeta, límites de mano y una activación por ronda.
4. Resolver Escudo, Reflejo e Invisibilidad antes de aplicar un ataque; un ataque reflejado se resuelve una sola vez contra su atacante y no vuelve a reflejarse.
5. Consumir Salvavidas en la ruta de expiración/eliminación por explosión, sin impedir ataques directos.
6. Aplicar Segunda oportunidad en el validador de respuesta sin abrir un tercer intento a quien no tenga el efecto; mantener el pase aleatorio normal después de dos fallos cuando no exista esa protección.
7. Aplicar Doble recompensa dentro de la misma transacción que acredita la participación válida.
8. Aplicar Congelar reloj en todas las rutas que consultan, vencen o avanzan relojes, no solo en la vista del cliente.
9. Aplicar A toda velocidad al crear el siguiente turno individual elegible.
10. Registrar eventos públicos sin revelar cartas privadas, credenciales ni manos de otros jugadores.

## Requisitos de interfaz

- Las 18 cartas deben mostrar descripción, estado y animación.
- Solo se muestra el botón Activar cuando el jugador tiene la papa, su turno está vigente y el efecto está desplegado.
- Los efectos que requieren objetivo muestran una lista de jugadores activos elegibles.
- Las cartas usadas quedan visualmente atenuadas.
- Los eventos de activación se muestran a todos los jugadores con animación y texto de resultado.
- Respetar `prefers-reduced-motion`.
- No mostrar “Próximamente” como si la carta estuviera disponible para jugar: las cartas sin efecto conectado permanecen deshabilitadas.

## Pruebas de aceptación

- Dos activaciones simultáneas de la misma carta solo consumen una.
- Un jugador no puede usar una carta ajena ni activar más de una en la misma ronda.
- Las defensas bloquean exactamente el ataque definido y se consumen según su regla.
- Reflejo no crea ciclos.
- Las cartas de tiempo no reinician el reloj global ni mezclan los dos relojes.
- El límite de 60 segundos de Tiempo extra no puede superarse por llamadas concurrentes.
- Segunda oportunidad no permite intentos adicionales ilimitados.
- Doble recompensa se consume una sola vez y solo en respuesta válida.
- Robo de carta y Regalo sorpresa nunca superan 3 cartas disponibles.
- Eliminación no se extiende a la siguiente ronda.
- Un único jugador elegible por efectos no provoca finalización anticipada.
- Los jugadores no reciben datos de inventario ajeno.
- La partida sin tarjetas conserva el comportamiento previo.
