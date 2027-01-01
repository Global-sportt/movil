import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../bookings/booking_labels.dart';
import '../bookings/my_bookings_repository.dart';

/// Tope del bloqueo exclusivo de una reserva pendiente de pago con tarjeta.
const bookingCardHoldLimit = Duration(minutes: 8);

/// Tiempo restante del bloqueo de pago según `expiresAt` de la API.
///
/// El servidor limita el bloqueo a 8 minutos; si por configuración devolviera
/// un plazo mayor, la vista no promete más de ese tope. Un vencimiento en el
/// pasado se muestra en cero.
Duration? bookingPaymentRemaining(DateTime? expiresAt, DateTime now) {
  if (expiresAt == null) return null;
  final difference = expiresAt.difference(now);
  if (difference <= Duration.zero) return Duration.zero;
  if (difference > bookingCardHoldLimit) return bookingCardHoldLimit;
  return difference;
}

/// Cuenta regresiva en `mm:ss`; 8 minutos se muestra como `08:00`.
String formatBookingCountdown(Duration remaining) {
  final seconds = remaining <= Duration.zero
      ? 0
      : (remaining.inMilliseconds / 1000).ceil();
  final minutes = seconds ~/ 60;
  final rest = seconds % 60;
  return '${minutes.toString().padLeft(2, '0')}:'
      '${rest.toString().padLeft(2, '0')}';
}

/// El bloqueo de la reserva pendiente ya venció según el vencimiento original.
bool bookingHoldExpired(DateTime? expiresAt, DateTime now) =>
    expiresAt != null && !expiresAt.isAfter(now);

/// Estado del pago separado del estado de la reserva.
String bookingPaymentStatusText(MyBooking booking) {
  final label = bookingPaymentStatusLabel(booking.paymentStatus);
  if (label != null) return label;
  return switch (booking.paymentMethod) {
    'cash' => 'Pago en el establecimiento',
    'transfer' =>
      booking.status == 'pending_payment'
          ? 'Pendiente de transferencia'
          : 'No informado',
    'card' =>
      booking.status == 'pending_payment' ? 'Pendiente' : 'No informado',
    _ => 'No informado',
  };
}

String transferInstructionsError(Object? error) {
  if (error is Failure) {
    switch (error.code) {
      case 'TRANSFER_KEY_NOT_AVAILABLE':
      case 'BOOKING_NOT_PENDING_PAYMENT':
        return 'La llave de transferencia no está disponible para esta reserva.';
      case 'PAYMENT_METHOD_NOT_TRANSFER':
        return 'Esta reserva no se paga por transferencia.';
      case 'BOOKING_EXPIRED':
        return 'El plazo de la reserva venció.';
    }
    if (error.status == 409) {
      return 'La llave de transferencia no está disponible para esta reserva.';
    }
    if (error.status == 404) return 'Esa reserva ya no está disponible.';
  }
  return errorMessage(error);
}

/// Abre un enlace fuera de la app. Se inyecta para poder probar la apertura
/// del portal sin lanzar un navegador real.
typedef ExternalLinkLauncher = Future<bool> Function(Uri uri);

final externalLinkLauncherProvider = Provider<ExternalLinkLauncher>(
  (ref) =>
      (uri) async => launchUrl(uri, mode: LaunchMode.externalApplication),
);

/// Copia texto al portapapeles; inyectable en pruebas.
typedef ClipboardCopier = Future<void> Function(String text);

final clipboardCopierProvider = Provider<ClipboardCopier>(
  (ref) =>
      (text) => Clipboard.setData(ClipboardData(text: text)),
);

/// Esperas del sondeo acotado después de volver del portal o del segundo
/// plano. Se detiene al llegar a un estado terminal o al agotar la lista.
final bookingPaymentPollDelaysProvider = Provider<List<Duration>>(
  (ref) => const [
    Duration.zero,
    Duration(milliseconds: 600),
    Duration(milliseconds: 1200),
    Duration(milliseconds: 2000),
    Duration(milliseconds: 3000),
    Duration(milliseconds: 4000),
    Duration(milliseconds: 5000),
  ],
);
