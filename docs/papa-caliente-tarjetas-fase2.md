# Papa Caliente KINGO — Fase 2 (interfaz y reglas pendientes)

## Cambios visuales incluidos en esta entrega
- Las cartas disponibles se presentan como tarjetas ilustradas con entrada 3D escalonada y un brillo breve al repartirse.
- Las cartas usadas se distinguen visualmente y se muestran atenuadas.
- La animación respeta `prefers-reduced-motion`.
- Después del segundo intento incorrecto, aparece un panel destacado y animado con el botón **PASAR TURNO**.
- El estado privado de intentos se consulta mediante `papa_caliente_mi_turno_estado`; no se expone en el estado público de la sala.
- El botón aparece tras dos intentos incorrectos y solo se habilita si el servidor confirma que existe otro jugador activo y que ambos relojes siguen vigentes.
- La selección del destinatario sigue siendo aleatoria y la valida el servidor mediante `papa_caliente_pasarpapa`; el cliente no elige ni manipula el destino.

## Infraestructura añadida en esta continuación
- Se agrega un feed RPC de eventos públicos separado del inventario privado. Filtra los eventos de reparto para no revelar cartas ajenas y devuelve únicamente metadatos seguros de activaciones/circulación.
- Todos los clientes consultan el feed y muestran una animación compartida cuando reciben un evento `tarjeta_activada`.
- Se agrega base de datos para orden persistente de participantes, sentido de circulación, exclusión temporal por ronda y acumulación de tiempo extra con límite de 60 segundos.
- El inicio de una partida asigna el orden de circulación por antigüedad de ingreso. El pase automático por dos fallos conserva la selección aleatoria en servidor.

## Alcance funcional que sigue pendiente
Esta continuación prepara infraestructura, pero todavía no habilita el uso de efectos de las 18 tarjetas. No se debe presentar como implementado el uso de Escudo, Reflejo, Reverso, Revolución, Eliminación, tiempo extra u otros efectos. El sentido de circulación y las exclusiones temporales aún no se activan desde una RPC de uso de tarjeta; falta conectar esos campos a efectos transaccionales y a una animación de escenario con estado de resolución.

## Reglas de servidor que deben respetarse al completar los efectos
- Circulación secuencial persistente; Reverso invierte el sentido y Revolución genera una nueva secuencia.
- Una tarjeta por activación; el anfitrión habilita las tarjetas por sala antes de iniciar.
- Eliminación aplica solo a la ronda actual; el jugador regresa en la siguiente.
- Si queda un solo jugador activo por efectos de tarjetas, la partida espera y no finaliza anticipadamente.
- El reloj de ronda y el reloj individual son independientes.
- Tiempo extra no puede superar 60 segundos acumulados por ronda.
- Pasar turno tras dos respuestas incorrectas asigna un destinatario aleatorio en servidor y no reinicia el reloj global.

## Validación
- Verificar sintaxis JavaScript, CSS y renderizado de interfaz.
- Probar visualmente reparto inicial, carta por ronda, cartas usadas, feed de eventos compartidos y preferencia de movimiento reducido.
- Verificar que el feed público nunca devuelve eventos `reparto_inicial` o `reparto_ronda`, ni inventarios privados.
- Aplicar en entorno de validación, en orden, las migraciones `20261222233000_papa_caliente_estado_privado_intentos.sql`, `20261222235000_papa_caliente_circulacion_base.sql` y `20261222235500_papa_caliente_eventos_publicos.sql`.
- Probar dos respuestas incorrectas y confirmar que el botón aparece tras el segundo rechazo, no antes; verificar que un participante distinto no recibe el contador privado.
- Verificar que el botón no aparece como accionable si no existe otro jugador activo o si venció cualquiera de los relojes.
- Probar la RPC con expiración de participación y de ronda, para asegurar que el botón no extienda el reloj ni permita pasar después del cierre.
- Verificar inicio con orden estable de participantes, avance de ronda, expiración de exclusiones y límite de tiempo extra de 60 segundos.
- No aplicar cambios de esquema a producción desde esta rama.


## Fase 2 — activación transaccional inicial (borrador técnico)

Se incorpora la migración `20261223090000_papa_caliente_tarjetas_activar_inicial.sql` con la RPC `papa_caliente_tarjeta_activar`. La función valida credenciales KINGO, sala, participante actual, ambos relojes y estado de la carta; bloquea la sala y la fila de inventario para impedir doble consumo concurrente; consume la carta y aplica el efecto dentro de la misma transacción; y emite `tarjeta_activada` en el feed público sin incluir datos de la mano privada.

Efectos habilitados en esta primera entrega:
- **Eliminación:** excluye al objetivo hasta finalizar la ronda actual; la exclusión es temporal.
- **Pasar turno:** entrega la papa al objetivo elegido y conserva el reloj global.

**Reverso y Revolución siguen bloqueadas**: los campos persistentes de sentido y orden están preparados, pero el avance ordinario aún no consume esos valores para elegir al siguiente jugador. No se muestran como jugables hasta conectar esa regla de extremo a extremo. Las demás cartas también permanecen como “Próximamente”. La regla de pase aleatorio tras dos fallos no se modifica.

### Validación y límites
- La migración no se ha aplicado a ninguna base de datos.
- No se han ejecutado pruebas PostgreSQL, de concurrencia ni de navegador/multijugador.
- El cambio no habilita automáticamente tarjetas en salas ni publica producción.
- La circulación secuencial automática entre participaciones aún requiere conectar el sentido y orden persistentes con el avance ordinario; Reverso y Revolución ya modifican esos valores, pero no se afirma que toda la rotación automática esté terminada.


## Actualización — circulación secuencial conectada

La migración adicional `20261223103000_papa_caliente_circulacion_secuencial.sql` conecta el avance ordinario con `orden_circulacion` y `sentido_circulacion`:
- El siguiente participante se elige en secuencia, respetando el sentido actual y dando la vuelta al final de la lista.
- **Reverso** invierte el sentido y ahora queda habilitada en la interfaz.
- **Revolución** genera una nueva secuencia aleatoria entre todos los participantes y ahora queda habilitada en la interfaz.
- **Eliminación** y **Pasar turno** mantienen sus efectos existentes.
- El pase aleatorio tras dos intentos incorrectos permanece separado: `papa_caliente_pasarpapa` escoge al destinatario aleatoriamente en el servidor y llama al avance con un destino explícito. El avance secuencial ordinario solo se usa cuando no se entrega destino.
- La espera cuando las exclusiones temporales dejan un único participante elegible se conserva; no se finaliza la partida por esa única razón.

Las otras tarjetas continúan pendientes. La migración no se ha aplicado a ninguna base de datos; tampoco se ha probado todavía en PostgreSQL real ni en una sala multijugador. La sintaxis JavaScript se debe volver a validar tras este cambio. No publicar ni fusionar hasta completar esas pruebas.


### Ajuste final del pase ordinario
Después de una palabra válida, el botón **Pasar la papa** ya no pide elegir un destinatario: el servidor avanza al siguiente participante según el orden y sentido vigentes. La RPC ignora cualquier destino legado enviado por clientes antiguos y aplica siempre la secuencia. Esto no afecta la carta **Pasar turno**, que sí permite seleccionar un objetivo, ni el pase tras dos intentos incorrectos, que sigue seleccionando aleatoriamente en servidor.
