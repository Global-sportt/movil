import 'package:flutter_test/flutter_test.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/bookings/booking_labels.dart';
import 'package:movil/features/bookings/my_bookings_repository.dart';

import 'mocks/my_bookings_mock.dart';

MyBooking _booking({
  Json? json,
  String status = 'confirmed',
  String startsAt = upcomingStarts,
  String endsAt = upcomingEnds,
  bool extensions = true,
  String? timezone = 'America/Bogota',
}) => MyBooking.fromJson(
  json ??
      bookingJson(
        status: status,
        startsAt: startsAt,
        endsAt: endsAt,
        extensions: extensions,
        timezone: timezone,
      ),
);

void main() {
  test('un hold vencido desaparece de próximas sin esperar la limpieza', () {
    final booking = MyBooking.fromJson(expiredPendingBookingJson());
    expect(isUpcomingBooking(booking, fixedNow), isFalse);
    expect(
      nextUpcomingBoundary([
        booking,
      ], fixedNow.subtract(const Duration(seconds: 1))),
      fixedNow,
    );
    expect(nextUpcomingBoundary([booking], fixedNow), isNull);
  });

  test('rótulos de estado, medio de pago y estado de pago del cliente web', () {
    expect(bookingStatusLabel('pending_payment'), 'Pendiente de pago');
    expect(bookingStatusLabel('confirmed'), 'Confirmada');
    expect(bookingStatusLabel('checked_in'), 'En cancha');
    expect(bookingStatusLabel('completed'), 'Completada');
    expect(bookingStatusLabel('cancelled'), 'Cancelada');
    expect(bookingStatusLabel('expired'), 'Vencida');
    expect(bookingStatusLabel('no_show'), 'No asistió');
    expect(bookingStatusLabel('otro'), 'otro');

    expect(bookingPaymentMethodLabel('cash'), 'Efectivo');
    expect(bookingPaymentMethodLabel('transfer'), 'Transferencia');
    expect(bookingPaymentMethodLabel('card'), 'Tarjeta');
    expect(bookingPaymentMethodLabel('otro'), 'otro');

    expect(bookingPaymentStatusLabel(null), isNull);
    expect(bookingPaymentStatusLabel('pending'), 'Pendiente');
    expect(bookingPaymentStatusLabel('paid'), 'Pagado');
    expect(bookingPaymentStatusLabel('refunded'), 'Reembolsado');
    expect(bookingPaymentStatusLabel('not_required'), 'No requiere pago');
    expect(bookingPaymentStatusLabel('otro'), 'otro');
  });

  test('Próximas e Historial usan estado activo e instante de fin', () {
    for (final status in ['pending_payment', 'confirmed', 'checked_in']) {
      expect(isActiveBookingStatus(status), isTrue);
      expect(isUpcomingBooking(_booking(status: status), fixedNow), isTrue);
    }
    for (final status in ['completed', 'cancelled', 'expired', 'no_show']) {
      expect(isActiveBookingStatus(status), isFalse);
      expect(isUpcomingBooking(_booking(status: status), fixedNow), isFalse);
    }
    expect(
      isUpcomingBooking(
        _booking(
          startsAt: '2027-01-03T15:00:00.000Z',
          endsAt: '2027-01-04T12:00:00.000Z',
        ),
        fixedNow,
      ),
      isFalse,
    );
    expect(
      isUpcomingBooking(
        _booking(
          startsAt: '2027-01-03T15:00:00.000Z',
          endsAt: '2027-01-04T12:00:01.000Z',
        ),
        fixedNow,
      ),
      isTrue,
    );
  });

  test('solo se cancela antes del inicio y en estados pendientes', () {
    expect(canCancelBooking(_booking(), fixedNow), isTrue);
    expect(
      canCancelBooking(_booking(status: 'pending_payment'), fixedNow),
      isTrue,
    );
    expect(
      canCancelBooking(
        _booking(
          startsAt: '2027-01-04T10:00:00.000Z',
          endsAt: '2027-01-04T14:00:00.000Z',
        ),
        fixedNow,
      ),
      isFalse,
    );
    expect(canCancelBooking(_booking(status: 'checked_in'), fixedNow), isFalse);
    expect(canCancelBooking(_booking(status: 'cancelled'), fixedNow), isFalse);
    expect(canCancelBooking(_booking(status: 'expired'), fixedNow), isFalse);
  });

  test('fecha, franja y precio usan la zona del establecimiento', () {
    final bogota = _booking();
    expect(bookingTimezone(bogota), 'America/Bogota');
    expect(bookingDayLabel(bogota), 'mar 5 ene 2027');
    expect(bookingTimeRange(bogota), '10:00 – 11:00');
    expect(bookingPriceLabel(bogota), 'COP 45.000');

    final tokyo = _booking(timezone: 'Asia/Tokyo');
    expect(bookingDayLabel(tokyo), 'mié 6 ene 2027');
    expect(bookingTimeRange(tokyo), '00:00 – 01:00');

    final sinZona = _booking(extensions: false);
    expect(bookingTimezone(sinZona), 'America/Bogota');
    expect(bookingTimeRange(sinZona), '10:00 – 11:00');

    final dolares = MyBooking.fromJson(
      bookingJson(totalMinor: '1234', currency: 'USD'),
    );
    expect(bookingPriceLabel(dolares), 'USD 12,34');
  });

  test('nombres con respaldos del cliente web cuando faltan extensiones', () {
    final completa = _booking();
    expect(bookingListName(completa), 'Cancha Norte');
    expect(bookingEstablishmentLabel(completa), 'Sede Norte');
    expect(bookingCourtLabel(completa), 'Cancha Norte');

    final sinExtensiones = _booking(extensions: false);
    expect(bookingListName(sinExtensiones), 'Reserva');
    expect(bookingEstablishmentLabel(sinExtensiones), 'Sede de la reserva');
    expect(bookingCourtLabel(sinExtensiones), 'Cancha');
  });

  test('errores de reservas: 404 con mensaje propio', () {
    expect(
      bookingErrorMessage(const Failure(Problem.http, 404)),
      'Esa reserva ya no está disponible.',
    );
    expect(
      bookingErrorMessage(const Failure(Problem.connection)),
      const Failure(Problem.connection).message,
    );
  });

  test('límites temporales para reclasificar y ocultar cancelación', () {
    final booking = _booking();
    expect(nextUpcomingBoundary([booking], fixedNow), booking.endsAt);
    expect(nextUpcomingBoundary([booking], booking.endsAt), isNull);
    expect(
      nextUpcomingBoundary([_booking(status: 'cancelled')], fixedNow),
      isNull,
    );
    final later = MyBooking.fromJson(
      bookingJson(
        id: 'later',
        startsAt: '2027-01-06T15:00:00.000Z',
        endsAt: '2027-01-06T16:00:00.000Z',
      ),
    );
    expect(nextUpcomingBoundary([later, booking], fixedNow), booking.endsAt);
    expect(nextCancelBoundary(booking, fixedNow), booking.startsAt);
    expect(nextCancelBoundary(booking, booking.startsAt), isNull);
    expect(nextCancelBoundary(_booking(status: 'cancelled'), fixedNow), isNull);
  });
}
