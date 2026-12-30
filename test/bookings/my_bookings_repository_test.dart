import 'package:flutter_test/flutter_test.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/auth/session_repository.dart';
import 'package:movil/features/bookings/my_bookings_repository.dart';

import 'mocks/my_bookings_mock.dart';

void main() {
  group('MyBookingsRepository', () {
    test('lista las reservas propias con paginación por cursor', () async {
      final session = FakeSession(Role.customer)
        ..onGet = (path, params) async => bookingsPageJson(
          [bookingJson()],
          nextCursor: 'cursor-2',
          hasMore: true,
        );
      final result = await MyBookingsRepository(session).list();
      expect(session.gets.single.path, listPath);
      expect(session.gets.single.params, {'limit': 20});
      expect(result.items.single.publicCode, 'RES-1001');
      expect(result.items.single.establishmentName, 'Sede Norte');
      expect(result.items.single.establishmentTimezone, 'America/Bogota');
      expect(result.items.single.spaceName, 'Cancha Norte');
      expect(result.items.single.paymentStatus, 'paid');
      expect(result.nextCursor, 'cursor-2');
      expect(result.hasMore, isTrue);

      await MyBookingsRepository(session).list(cursor: 'cursor-2');
      expect(session.gets.last.params, {'limit': 20, 'cursor': 'cursor-2'});
    });

    test('acepta la lista legacy y no pagina sin cursor', () async {
      final session = FakeSession(Role.customer)
        ..onGet = (path, params) async => [bookingJson()];
      final legacy = await MyBookingsRepository(session).list();
      expect(legacy.items, hasLength(1));
      expect(legacy.nextCursor, isNull);
      expect(legacy.hasMore, isFalse);

      session.onGet = (path, params) async =>
          bookingsPageJson([bookingJson()], hasMore: true);
      final withoutCursor = await MyBookingsRepository(session).list();
      expect(withoutCursor.hasMore, isFalse);
    });

    test('rechaza respuestas inválidas y reservas incompletas', () async {
      final session = FakeSession(Role.customer);
      final repository = MyBookingsRepository(session);
      session.onGet = (path, params) async => 'texto';
      await expectLater(
        repository.list(),
        throwsA(
          isA<Failure>().having((f) => f.kind, 'kind', Problem.invalidData),
        ),
      );
      session.onGet = (path, params) async =>
          bookingsPageJson([bookingJson(totalMinor: '45.000')]);
      await expectLater(
        repository.list(),
        throwsA(
          isA<Failure>().having((f) => f.kind, 'kind', Problem.invalidData),
        ),
      );
      session.onGet = (path, params) async => bookingsPageJson([
        {'id': 'sin-codigo'},
      ]);
      await expectLater(
        repository.list(),
        throwsA(
          isA<Failure>().having((f) => f.kind, 'kind', Problem.invalidData),
        ),
      );
    });

    test('consulta el detalle propio y tolera extensiones ausentes', () async {
      final session = FakeSession(Role.customer)
        ..onGet = (path, params) async =>
            bookingJson(extensions: false, paymentStatus: null);
      final booking = await MyBookingsRepository(session).detail(upcomingId);
      expect(session.gets.single.path, detailPath);
      expect(session.gets.single.params, isNull);
      expect(booking.id, upcomingId);
      expect(booking.establishmentName, isNull);
      expect(booking.establishmentTimezone, isNull);
      expect(booking.spaceName, isNull);
      expect(booking.paymentStatus, isNull);
      expect(booking.totalMinor, BigInt.from(45000));
    });

    test('cancela con POST y devuelve la reserva actualizada', () async {
      final session = FakeSession(Role.customer)
        ..onPost = (path, body, headers) async =>
            bookingJson(status: 'cancelled');
      final booking = await MyBookingsRepository(session).cancel(upcomingId);
      expect(session.posts.single.path, cancelPath);
      expect(session.posts.single.body, isEmpty);
      expect(booking.status, 'cancelled');
    });
  });
}
