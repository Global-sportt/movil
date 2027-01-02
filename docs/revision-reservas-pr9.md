# Revisión del PR móvil 9 frente a ClickUp

Referencia: https://github.com/Global-sportt/movil/pull/9 (feature/movil-reservas).

| Tarea | Cobertura y resultado |
| --- | --- |
| [Vista de pago](https://app.clickup.com/t/17tj301mvaw) | Resumen, acceso desde confirmación y detalle, variantes por medio, errores y estados terminales. La API complementaria incorpora nombre/zona de sede, cancha y estado de pago al listado y detalle propios. |
| [Tarjeta y portal](https://app.clickup.com/t/17tj301mvax) | Enlace sin credenciales, consulta previa, bloqueo por vencimiento; se bloquea también si falta expiresAt. |
| [Transferencia y copia](https://app.clickup.com/t/17tj301mvay) | Consulta de instrucciones y portapapeles, error/reintento y separación de confirmación/pago. La API complementaria habilita reservas confirmadas. |
| [Efectivo](https://app.clickup.com/t/17tj301mvaz) | Importe y moneda de API; sin enlace de tarjeta ni llave. |
| [Cuenta regresiva](https://app.clickup.com/t/17tj301mve0) | Vencimiento original, refresco al reanudar, cambio de franja/fecha ante conflicto. Los holds vencidos salen de Próximas al vencer, sin esperar al proceso del servidor. |
| [Integración del medio](https://app.clickup.com/t/17tj301mva6) | cash/transfer/card se envían y se leen de la API. Falta ejecutar el recorrido en dispositivos contra el entorno desplegado. |
| [Retorno DaviPay](https://app.clickup.com/t/17tj301mva8) | Sondeo acotado y estado confirmado únicamente por API. Falta prueba real de sandbox y verificar caducidad del checkout alojado. |
| [Validación de creación](https://app.clickup.com/t/17tj301mva9), [Android/iOS](https://app.clickup.com/t/17tj301mvb0), [Reelección de franja](https://app.clickup.com/t/17tj301mve2) | Hay regresiones automatizadas; no sustituyen ejecución en Android/iOS con cuentas sandbox y portal desplegado. Permanecen pendientes de esa evidencia. |

## Correcciones adicionales del móvil

- Una recarga fallida conserva el último detalle recibido; no vuelve a un `initial` antiguo que podría mostrar instrucciones después de una cancelación.
- Las reservas por transferencia en cancha muestran el pago registrado o remiten a la sede, sin pedir la llave.
- Las reservas expiradas se rotulan Vencida.
- Los datos/dobles del pago se extraen a `test/booking/mocks/booking_payment_mock.dart`.

## Dependencias y límites

- [Instrucciones de transferencia de API](https://app.clickup.com/t/17tj301mvaq): corrección en [API PR 97](https://github.com/Global-sportt/api/pull/97), rama `fix/pagos-reservas-movil`, preservando titularidad, snapshot y rechazos de estados terminales. La llave no se añade al listado ni al detalle.
- [Bloqueo de ocho minutos](https://app.clickup.com/t/17tj301mvb1): la API complementaria limita nuevas reservas y adapta holds existentes; retira los vencidos al insertar una reserva que los solapa, sin esperar al temporizador. Se conserva la fila `expired` como evidencia para idempotencia y conciliación tardía, porque borrar en cascada destruiría registros de pago. No se presenta como un borrado físico terminado.
- El inicio del checkout se serializa por reserva y revalida estado y vencimiento después del bloqueo y de la llamada al proveedor. La integración de pasarela no expone caducidad/cancelación de sesiones alojadas. El bloqueo de botones y el rechazo de confirmaciones tardías no prueban que un checkout ya abierto deje de cobrar: se necesita contrato/documentación del proveedor y evidencia sandbox. No se habilita débito automático.
- [Cuenta regresiva del portal](https://app.clickup.com/t/17tj301mve1) pertenece al cliente web y no está incluida en el PR móvil.

No se han marcado como completadas las validaciones manuales ni las dependencias externas sin evidencia.
