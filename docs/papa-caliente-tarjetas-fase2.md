# Papa Caliente KINGO — Fase 2 (interfaz y reglas pendientes)

## Cambios visuales incluidos en esta entrega
- Las cartas disponibles se presentan como tarjetas ilustradas con entrada 3D escalonada y un brillo breve al repartirse.
- Las cartas usadas se distinguen visualmente y se muestran atenuadas.
- La animación respeta `prefers-reduced-motion`.
- Después del segundo intento incorrecto, aparece un panel destacado y animado con el botón **PASAR TURNO**.
- El estado privado de intentos se consulta mediante `papa_caliente_mi_turno_estado`; no se expone en el estado público de la sala.
- El botón aparece tras dos intentos incorrectos y solo se habilita si el servidor confirma que existe otro jugador activo y que ambos relojes siguen vigentes.
- La selección del destinatario sigue siendo aleatoria y la valida el servidor mediante `papa_caliente_pasarpapa`; el cliente no elige ni manipula el destino.

## Alcance funcional que sigue pendiente
Esta entrega no habilita todavía el uso de efectos de las 18 tarjetas. La mano sigue siendo privada y las cartas se reparten según la fase 1. No se debe presentar como implementado el uso de Escudo, Reflejo, Reverso, Revolución, Eliminación, tiempo extra u otros efectos hasta completar RPC transaccionales y pruebas de concurrencia.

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
- Probar visualmente reparto inicial, carta por ronda, cartas usadas y preferencia de movimiento reducido.
- Aplicar en entorno de validación la migración `20261222233000_papa_caliente_estado_privado_intentos.sql`.
- Probar dos respuestas incorrectas y confirmar que el botón aparece tras el segundo rechazo, no antes; verificar que un participante distinto no recibe el contador privado.
- Verificar que el botón no aparece como accionable si no existe otro jugador activo o si venció cualquiera de los relojes.
- Probar la RPC con expiración de participación y de ronda, para asegurar que el botón no extienda el reloj ni permita pasar después del cierre.
- No aplicar cambios de esquema a producción desde esta rama.
