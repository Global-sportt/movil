import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../core/api.dart';
import '../discovery/courts_section.dart';
import 'my_bookings_repository.dart';

/// Rótulos tomados del cliente web (`dashboard/bookingView`).
const _statusLabels = {
  'pending_payment': 'Pendiente de pago',
  'confirmed': 'Confirmada',
  'checked_in': 'En cancha',
  'completed': 'Completada',
  'cancelled': 'Cancelada',
  'expired': 'Vencida',
  'no_show': 'No asistió',
};

const _paymentMethodLabels = {
  'cash': 'Efectivo',
  'transfer': 'Transferencia',
  'card': 'Tarjeta',
};

const _paymentStatusLabels = {
  'pending': 'Pendiente',
  'paid': 'Pagado',
  'refunded': 'Reembolsado',
  'not_required': 'No requiere pago',
};

/// Estados con los que la reserva sigue activa en el cliente web.
const _activeStatuses = {'pending_payment', 'confirmed', 'checked_in'};

const _cancellableStatuses = {'pending_payment', 'confirmed'};

String bookingStatusLabel(String status) => _statusLabels[status] ?? status;

String bookingPaymentMethodLabel(String method) =>
    _paymentMethodLabels[method] ?? method;

String? bookingPaymentStatusLabel(String? status) =>
    status == null ? null : (_paymentStatusLabels[status] ?? status);

bool isActiveBookingStatus(String status) => _activeStatuses.contains(status);

/// Próxima: sigue activa y su franja todavía no termina.
bool isUpcomingBooking(MyBooking booking, DateTime now) =>
    isActiveBookingStatus(booking.status) &&
    !(booking.status == 'pending_payment' &&
        booking.expiresAt != null &&
        !booking.expiresAt!.isAfter(now)) &&
    booking.endsAt.isAfter(now);

/// El Cliente puede cancelar solo una reserva propia pendiente o confirmada
/// antes de su hora de inicio; la API además valida el día operativo abierto.
bool canCancelBooking(MyBooking booking, DateTime now) =>
    _cancellableStatuses.contains(booking.status) &&
    booking.startsAt.isAfter(now);

/// El cliente web usa `America/Bogota` cuando la API no informa la zona.
String bookingTimezone(MyBooking booking) {
  final zone = booking.establishmentTimezone?.trim();
  return zone == null || zone.isEmpty ? 'America/Bogota' : zone;
}

bool _zonesReady = false;

DateTime _inVenueZone(DateTime instant, String timezone) {
  if (!_zonesReady) {
    tzdata.initializeTimeZones();
    _zonesReady = true;
  }
  try {
    return tz.TZDateTime.from(instant, tz.getLocation(timezone));
  } on tz.LocationNotFoundException {
    return instant.toLocal();
  }
}

String bookingDayLabel(MyBooking booking, {String? timezone}) => dateLabel(
  _inVenueZone(booking.startsAt, timezone ?? bookingTimezone(booking)),
);

String bookingTimeRange(MyBooking booking, {String? timezone}) {
  final zone = timezone ?? bookingTimezone(booking);
  return '${slotTime(booking.startsAt, timezone: zone)} – '
      '${slotTime(booking.endsAt, timezone: zone)}';
}

String bookingPriceLabel(MyBooking booking) =>
    formatPrice(booking.totalMinor, booking.currency);

/// Nombres de cancha/sede con los respaldos del cliente web cuando la API
/// todavía no envía las extensiones de la reserva.
String bookingListName(MyBooking booking) => booking.spaceName ?? 'Reserva';

String bookingEstablishmentLabel(MyBooking booking) =>
    booking.establishmentName ?? 'Sede de la reserva';

String bookingCourtLabel(MyBooking booking) => booking.spaceName ?? 'Cancha';

String bookingErrorMessage(Object? error) =>
    error is Failure && error.status == 404
    ? 'Esa reserva ya no está disponible.'
    : errorMessage(error);

/// Próximo instante en que una reserva activa termina y sale de Próximas.
DateTime? nextUpcomingBoundary(Iterable<MyBooking> bookings, DateTime now) {
  DateTime? next;
  for (final booking in bookings) {
    if (!isUpcomingBooking(booking, now)) continue;
    final expiry = booking.status == 'pending_payment'
        ? booking.expiresAt
        : null;
    final boundary = expiry != null && expiry.isBefore(booking.endsAt)
        ? expiry
        : booking.endsAt;
    if (next == null || boundary.isBefore(next)) next = boundary;
  }
  return next;
}

/// Próximo instante en que la reserva deja de ser cancelable por el Cliente.
DateTime? nextCancelBoundary(MyBooking booking, DateTime now) {
  if (!canCancelBooking(booking, now)) return null;
  return booking.startsAt;
}
