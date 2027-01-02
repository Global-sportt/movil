import 'package:flutter_test/flutter_test.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/booking/booking_payment.dart';
import 'package:movil/features/bookings/my_bookings_repository.dart';

import '../bookings/mocks/my_bookings_mock.dart';

void main() {
  group('cuenta regresiva del pago con tarjeta', () {
    test(
      'calcula el tiempo restante desde expiresAt con tope de 8 minutos',
      () {
        final now = DateTime.utc(2027, 1, 4, 12);
        expect(bookingPaymentRemaining(null, now), isNull);
        expect(
          bookingPaymentRemaining(now.add(const Duration(minutes: 5)), now),
          const Duration(minutes: 5),
        );
        expect(
          bookingPaymentRemaining(now.add(const Duration(minutes: 20)), now),
          const Duration(minutes: 8),
        );
        expect(
          bookingPaymentRemaining(
            now.subtract(const Duration(seconds: 1)),
            now,
          ),
          Duration.zero,
        );
      },
    );

    test('formatea mm:ss y trata el vencimiento como expirado', () {
      expect(formatBookingCountdown(const Duration(minutes: 8)), '08:00');
      expect(
        formatBookingCountdown(const Duration(minutes: 7, seconds: 5)),
        '07:05',
      );
      expect(formatBookingCountdown(Duration.zero), '00:00');
      expect(formatBookingCountdown(const Duration(seconds: -3)), '00:00');
      final now = DateTime.utc(2027, 1, 4, 12);
      expect(
        bookingHoldExpired(now.add(const Duration(seconds: 1)), now),
        isFalse,
      );
      expect(bookingHoldExpired(now, now), isTrue);
      expect(bookingHoldExpired(null, now), isFalse);
    });
  });

  group('estado del pago', () {
    test('prioriza paymentStatus y separa el respaldo por medio', () {
      final booking = MyBooking.fromJson(
        bookingJson(
          status: 'pending_payment',
          paymentMethod: 'cash',
          paymentStatus: null,
        ),
      );
      expect(bookingPaymentStatusText(booking), 'Pago en el establecimiento');
      final card = MyBooking.fromJson(
        bookingJson(
          status: 'pending_payment',
          paymentMethod: 'card',
          paymentStatus: null,
        ),
      );
      expect(bookingPaymentStatusText(card), 'Pendiente');
      final transfer = MyBooking.fromJson(
        bookingJson(paymentMethod: 'transfer', paymentStatus: 'paid'),
      );
      expect(bookingPaymentStatusText(transfer), 'Pagado');
      final confirmedCard = MyBooking.fromJson(
        bookingJson(
          paymentMethod: 'card',
          status: 'confirmed',
          paymentStatus: null,
        ),
      );
      expect(bookingPaymentStatusText(confirmedCard), 'No informado');
      final paidCard = MyBooking.fromJson(
        bookingJson(
          paymentMethod: 'card',
          status: 'confirmed',
          paymentStatus: 'paid',
        ),
      );
      expect(bookingPaymentStatusText(paidCard), 'Pagado');
    });

    test('traduce los conflictos de instrucciones de transferencia', () {
      expect(
        transferInstructionsError(
          const Failure(Problem.http, 409, 'TRANSFER_KEY_NOT_AVAILABLE'),
        ),
        'La llave de transferencia no está disponible para esta reserva.',
      );
      expect(
        transferInstructionsError(
          const Failure(Problem.http, 409, 'BOOKING_NOT_PENDING_PAYMENT'),
        ),
        'La llave de transferencia no está disponible para esta reserva.',
      );
      expect(
        transferInstructionsError(
          const Failure(Problem.http, 409, 'BOOKING_EXPIRED'),
        ),
        'El plazo de la reserva venció.',
      );
      expect(
        transferInstructionsError(const Failure(Problem.http, 409)),
        'La llave de transferencia no está disponible para esta reserva.',
      );
      expect(
        transferInstructionsError(const Failure(Problem.http, 404)),
        'Esa reserva ya no está disponible.',
      );
    });
  });

  group('configuración del portal', () {
    test('arma el enlace de pago sin credenciales ni parámetros', () {
      final config = AppConfig(
        Environment.testing,
        'https://api.example.test/api/v1/',
        webUrl: 'https://portal.example.test',
      );
      final uri = config.bookingPaymentUri('abc-123');
      expect(
        uri.toString(),
        'https://portal.example.test/pagar/reserva/abc-123',
      );
      expect(uri.userInfo, isEmpty);
      expect(uri.hasQuery, isFalse);
      expect(uri.hasFragment, isFalse);
      final prefixed = AppConfig(
        Environment.testing,
        'https://api.example.test/api/v1/',
        webUrl: 'https://portal.example.test/mobile/',
      );
      expect(
        prefixed.bookingPaymentUri('abc-123').toString(),
        'https://portal.example.test/mobile/pagar/reserva/abc-123',
      );
    });

    test('valida WEB_APP_URL por entorno y exige valor al usarlo', () {
      expect(
        () => AppConfig(
          Environment.production,
          'https://api.example.test/api/v1/',
          webUrl: 'http://portal.example.test',
        ),
        throwsFormatException,
      );
      expect(
        () => AppConfig(
          Environment.testing,
          'https://api.example.test/api/v1/',
          webUrl: 'http://localhost:5173',
        ),
        throwsFormatException,
      );
      expect(
        () => AppConfig(
          Environment.production,
          'https://api.example.test/api/v1/',
          webUrl: 'https://user:pass@portal.example.test',
        ),
        throwsFormatException,
      );
      final local = AppConfig(
        Environment.development,
        'http://10.0.2.2:3000/api/v1/',
        webUrl: 'http://10.0.2.2:5173',
      );
      expect(
        local.bookingPaymentUri('id').toString(),
        'http://10.0.2.2:5173/pagar/reserva/id',
      );
      final missing = AppConfig(
        Environment.development,
        'http://10.0.2.2:3000/api/v1/',
      );
      expect(() => missing.bookingPaymentUri('id'), throwsFormatException);
    });
  });
}
