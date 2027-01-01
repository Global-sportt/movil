import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/auth/session_repository.dart';
import 'package:movil/features/auth/session_view_model.dart';
import 'package:movil/features/bookings/booking_detail_page.dart';
import 'package:movil/features/bookings/my_bookings_page.dart';
import 'package:movil/features/discovery/courts_section.dart';
import 'package:movil/features/discovery/home_page.dart';

import 'mocks/my_bookings_mock.dart';

Future<void> _pumpList(WidgetTester tester, FakeSession session) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sessionProvider.overrideWith(() => session),
        calendarClockProvider.overrideWithValue(() => fixedNow),
      ],
      child: const MaterialApp(home: MyBookingsPage()),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpDetail(
  WidgetTester tester,
  FakeSession session, {
  String id = upcomingId,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sessionProvider.overrideWith(() => session),
        calendarClockProvider.overrideWithValue(() => fixedNow),
      ],
      child: MaterialApp(home: BookingDetailPage(bookingId: id)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('separa Próximas e Historial con los datos de la API', (
    tester,
  ) async {
    final session = FakeSession(Role.customer)
      ..onGet = (path, params) async => bookingsPageJson([
        bookingJson(),
        bookingJson(
          id: historyId,
          publicCode: 'RES-1002',
          status: 'cancelled',
          startsAt: '2027-01-06T15:00:00.000Z',
          endsAt: '2027-01-06T16:00:00.000Z',
          spaceName: 'Cancha Sur',
          establishmentName: 'Sede Sur',
        ),
      ]);
    await _pumpList(tester, session);
    expect(session.gets.single.path, listPath);
    expect(session.gets.single.params, {'limit': 20});
    expect(find.text('Cancha Norte'), findsOneWidget);
    expect(find.text('Sede Norte'), findsOneWidget);
    expect(find.text('mar 5 ene 2027 · 10:00 – 11:00'), findsOneWidget);
    expect(find.text('Confirmada'), findsOneWidget);
    expect(find.text('COP 45.000'), findsOneWidget);
    expect(find.text('Cancha Sur'), findsNothing);
    await tester.tap(find.text('Historial'));
    await tester.pumpAndSettle();
    expect(find.text('Cancha Sur'), findsOneWidget);
    expect(find.text('Sede Sur'), findsOneWidget);
    expect(find.text('Cancelada'), findsOneWidget);
    expect(find.text('Cancha Norte'), findsNothing);
    await tester.tap(find.text('Próximas'));
    await tester.pumpAndSettle();
    expect(find.text('Cancha Norte'), findsOneWidget);
  });

  testWidgets('usa los respaldos del cliente web si faltan extensiones', (
    tester,
  ) async {
    final session = FakeSession(Role.customer)
      ..onGet = (path, params) async => bookingsPageJson([
        bookingJson(
          extensions: false,
          paymentStatus: null,
          status: 'pending_payment',
        ),
      ]);
    await _pumpList(tester, session);
    expect(find.text('Reserva'), findsOneWidget);
    expect(find.text('Sede de la reserva'), findsOneWidget);
    expect(find.text('Pendiente de pago'), findsOneWidget);
    expect(find.text('mar 5 ene 2027 · 10:00 – 11:00'), findsOneWidget);
  });

  testWidgets('carga más páginas con el cursor y deduplica por id', (
    tester,
  ) async {
    final session = FakeSession(Role.customer);
    session.onGet = (path, params) async {
      if (params?['cursor'] == 'cursor-2') {
        return bookingsPageJson([
          bookingJson(
            id: historyId,
            publicCode: 'RES-1002',
            status: 'cancelled',
            spaceName: 'Cancha Sur',
          ),
          bookingJson(
            publicCode: 'RES-1001',
            status: 'cancelled',
            spaceName: 'Cancha Duplicada',
          ),
        ]);
      }
      return bookingsPageJson(
        [bookingJson()],
        nextCursor: 'cursor-2',
        hasMore: true,
      );
    };
    await _pumpList(tester, session);
    expect(find.text('Cargar más reservas'), findsOneWidget);
    await tester.tap(find.text('Cargar más reservas'));
    await tester.pumpAndSettle();
    expect(session.gets, hasLength(2));
    expect(session.gets.last.params, {'limit': 20, 'cursor': 'cursor-2'});
    expect(find.text('Cargar más reservas'), findsNothing);
    expect(find.text('Cancha Duplicada'), findsNothing);
    await tester.tap(find.text('Historial'));
    await tester.pumpAndSettle();
    expect(find.text('Cancha Sur'), findsOneWidget);
    expect(find.text('Cancha Duplicada'), findsNothing);
  });

  testWidgets('estados vacíos por pestaña', (tester) async {
    final session = FakeSession(Role.customer)
      ..onGet = (path, params) async => bookingsPageJson(const []);
    await _pumpList(tester, session);
    expect(find.text('No tienes reservas próximas.'), findsOneWidget);
    await tester.tap(find.text('Historial'));
    await tester.pumpAndSettle();
    expect(
      find.text('Todavía no tienes reservas en tu historial.'),
      findsOneWidget,
    );
  });

  testWidgets('error de carga con reintento', (tester) async {
    var calls = 0;
    final session = FakeSession(Role.customer);
    session.onGet = (path, params) async {
      calls++;
      if (calls == 1) throw const Failure(Problem.connection);
      return bookingsPageJson([bookingJson()]);
    };
    await _pumpList(tester, session);
    expect(
      find.text(const Failure(Problem.connection).message),
      findsOneWidget,
    );
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Cancha Norte'), findsOneWidget);
    expect(session.gets, hasLength(2));
  });

  testWidgets('abre el detalle con estado de la reserva y del pago separados', (
    tester,
  ) async {
    final session = FakeSession(Role.customer)
      ..onGet = (path, params) async => bookingJson();
    await _pumpDetail(tester, session);
    expect(session.gets.single.path, detailPath);
    expect(find.text('Reserva RES-1001'), findsOneWidget);
    expect(find.text('RES-1001'), findsOneWidget);
    expect(find.text('Sede Norte'), findsOneWidget);
    expect(find.text('Cancha Norte'), findsOneWidget);
    expect(find.text('mar 5 ene 2027'), findsOneWidget);
    expect(find.text('10:00 – 11:00'), findsOneWidget);
    expect(find.text('Estado de la reserva'), findsOneWidget);
    expect(find.text('Confirmada'), findsOneWidget);
    expect(find.text('Medio de pago'), findsOneWidget);
    expect(find.text('Transferencia'), findsOneWidget);
    expect(find.text('Estado del pago'), findsOneWidget);
    expect(find.text('Pagado'), findsOneWidget);
    expect(find.text('Valor'), findsOneWidget);
    expect(find.text('COP 45.000'), findsOneWidget);
    expect(find.text('Cancelar reserva'), findsOneWidget);
  });

  testWidgets('sin estado de pago informado no inventa un pago', (
    tester,
  ) async {
    final session = FakeSession(Role.customer)
      ..onGet = (path, params) async => bookingJson(paymentStatus: null);
    await _pumpDetail(tester, session);
    expect(find.text('Estado del pago'), findsOneWidget);
    expect(find.text('No informado'), findsOneWidget);
    expect(find.text('Pagado'), findsNothing);
  });

  testWidgets('un id inválido no consulta la API', (tester) async {
    final session = FakeSession(Role.customer);
    await _pumpDetail(tester, session, id: 'no-es-uuid');
    expect(find.text('La reserva no es válida.'), findsOneWidget);
    expect(session.gets, isEmpty);
  });

  testWidgets('404 del detalle muestra aviso y permite reintentar', (
    tester,
  ) async {
    var calls = 0;
    final session = FakeSession(Role.customer);
    session.onGet = (path, params) async {
      calls++;
      if (calls == 1) throw const Failure(Problem.http, 404);
      return bookingJson();
    };
    await _pumpDetail(tester, session);
    expect(find.text('Esa reserva ya no está disponible.'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Sede Norte'), findsOneWidget);
    expect(session.gets.where((g) => g.path == detailPath), hasLength(2));
  });

  testWidgets('no permite cancelar una reserva ya iniciada', (tester) async {
    final session = FakeSession(Role.customer)
      ..onGet = (path, params) async => bookingJson(
        startsAt: '2027-01-04T10:00:00.000Z',
        endsAt: '2027-01-04T14:00:00.000Z',
      );
    await _pumpDetail(tester, session);
    expect(find.text('Confirmada'), findsOneWidget);
    expect(find.text('Cancelar reserva'), findsNothing);
  });

  testWidgets('cancela con confirmación y sincroniza listado y detalle', (
    tester,
  ) async {
    var cancelled = false;
    var listCalls = 0;
    var detailCalls = 0;
    final session = FakeSession(Role.customer);
    session.onGet = (path, params) async {
      if (path == listPath) {
        listCalls++;
        return bookingsPageJson([
          bookingJson(status: cancelled ? 'cancelled' : 'confirmed'),
        ]);
      }
      if (path == detailPath) {
        detailCalls++;
        return bookingJson(status: cancelled ? 'cancelled' : 'confirmed');
      }
      throw StateError('GET no simulado: $path');
    };
    session.onPost = (path, body, headers) async {
      expect(path, cancelPath);
      cancelled = true;
      return bookingJson(status: 'cancelled');
    };
    await _pumpList(tester, session);
    expect(listCalls, 1);
    await tester.tap(find.byKey(const ValueKey('booking-card-$upcomingId')));
    await tester.pumpAndSettle();
    expect(detailCalls, 1);
    expect(find.text('Reserva RES-1001'), findsOneWidget);
    await tester.ensureVisible(find.text('Cancelar reserva'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar reserva'));
    await tester.pump();
    expect(find.text('¿Cancelar la reserva?'), findsOneWidget);
    await tester.tap(find.text('Volver'));
    await tester.pumpAndSettle();
    expect(session.posts, isEmpty);
    await tester.tap(find.text('Cancelar reserva'));
    await tester.pump();
    await tester.tap(find.text('Sí, cancelar'));
    await tester.pumpAndSettle();
    expect(session.posts.single.path, cancelPath);
    expect(session.posts.single.body, isEmpty);
    expect(find.text('Cancelada'), findsOneWidget);
    expect(find.text('Cancelar reserva'), findsNothing);
    expect(detailCalls, 2);
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    expect(listCalls, 2);
    expect(find.text('No tienes reservas próximas.'), findsOneWidget);
    await tester.tap(find.text('Historial'));
    await tester.pumpAndSettle();
    expect(find.text('Cancelada'), findsOneWidget);
  });

  testWidgets('conflicto al cancelar recarga el detalle y avisa', (
    tester,
  ) async {
    var detailCalls = 0;
    final session = FakeSession(Role.customer);
    session.onGet = (path, params) async {
      if (path == detailPath) {
        detailCalls++;
        return bookingJson(
          status: detailCalls == 1 ? 'confirmed' : 'cancelled',
        );
      }
      return bookingsPageJson(const []);
    };
    session.onPost = (path, body, headers) async {
      throw const Failure(Problem.http, 409);
    };
    await _pumpDetail(tester, session);
    await tester.ensureVisible(find.text('Cancelar reserva'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar reserva'));
    await tester.pump();
    await tester.tap(find.text('Sí, cancelar'));
    await tester.pumpAndSettle();
    expect(
      find.text('La reserva cambió de estado y ya no se puede cancelar.'),
      findsOneWidget,
    );
    expect(find.text('Cancelada'), findsOneWidget);
    expect(find.text('Cancelar reserva'), findsNothing);
    expect(detailCalls, 2);
  });

  testWidgets(
    'no ofrece cancelar mientras se relee el detalle tras un conflicto',
    (tester) async {
      var detailCalls = 0;
      final reload = Completer<Object?>();
      final session = FakeSession(Role.customer);
      session.onGet = (path, params) async {
        detailCalls++;
        if (detailCalls == 1) return bookingJson();
        return reload.future;
      };
      session.onPost = (path, body, headers) async {
        throw const Failure(Problem.http, 409);
      };
      await _pumpDetail(tester, session);
      await tester.ensureVisible(find.text('Cancelar reserva'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar reserva'));
      await tester.pump();
      await tester.tap(find.text('Sí, cancelar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // La recarga sigue pendiente: la reserva anterior no ofrece cancelar.
      expect(detailCalls, 2);
      expect(
        find.text('La reserva cambió de estado y ya no se puede cancelar.'),
        findsOneWidget,
      );
      expect(find.text('Confirmada'), findsOneWidget);
      expect(find.text('Cancelar reserva'), findsNothing);

      // Al llegar la recarga, manda el estado nuevo.
      reload.complete(bookingJson(status: 'cancelled'));
      await tester.pumpAndSettle();
      expect(find.text('Cancelada'), findsOneWidget);
      expect(find.text('Cancelar reserva'), findsNothing);
      expect(session.posts, hasLength(1));
    },
  );

  testWidgets(
    'conexión perdida al cancelar relee el detalle sin repetir el POST',
    (tester) async {
      var detailCalls = 0;
      final session = FakeSession(Role.customer);
      session.onGet = (path, params) async {
        detailCalls++;
        return bookingJson(
          status: detailCalls == 1 ? 'confirmed' : 'cancelled',
        );
      };
      session.onPost = (path, body, headers) async {
        throw const Failure(Problem.connection);
      };
      await _pumpDetail(tester, session);
      expect(find.text('Confirmada'), findsOneWidget);
      await tester.ensureVisible(find.text('Cancelar reserva'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar reserva'));
      await tester.pump();
      await tester.tap(find.text('Sí, cancelar'));
      await tester.pumpAndSettle();

      expect(session.posts, hasLength(1));
      expect(detailCalls, 2);
      expect(find.text('Cancelada'), findsOneWidget);
      expect(find.text('Cancelar reserva'), findsNothing);
    },
  );

  testWidgets('al volver del detalle el listado se actualiza con el servidor', (
    tester,
  ) async {
    var detailCalls = 0;
    final session = FakeSession(Role.customer);
    session.onGet = (path, params) async {
      if (path == listPath) {
        return bookingsPageJson([
          bookingJson(status: detailCalls > 0 ? 'cancelled' : 'confirmed'),
        ]);
      }
      if (path == detailPath) {
        detailCalls++;
        return bookingJson(status: 'cancelled');
      }
      throw StateError('GET no simulado: $path');
    };
    await _pumpList(tester, session);
    expect(find.text('Confirmada'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('booking-card-$upcomingId')));
    await tester.pumpAndSettle();
    expect(find.text('Reserva RES-1001'), findsOneWidget);
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Historial'));
    await tester.pumpAndSettle();
    expect(find.text('Cancelada'), findsOneWidget);
  });

  testWidgets('la cancelación sincroniza aunque se cierre el detalle antes', (
    tester,
  ) async {
    var cancelled = false;
    final pending = Completer<Json>();
    final session = FakeSession(Role.customer);
    session.onGet = (path, params) async {
      if (path == listPath) {
        return bookingsPageJson([
          bookingJson(status: cancelled ? 'cancelled' : 'confirmed'),
        ]);
      }
      if (path == detailPath) {
        return bookingJson(status: cancelled ? 'cancelled' : 'confirmed');
      }
      throw StateError('GET no simulado: $path');
    };
    session.onPost = (path, body, headers) {
      expect(path, cancelPath);
      return pending.future;
    };
    await _pumpList(tester, session);
    await tester.tap(find.byKey(const ValueKey('booking-card-$upcomingId')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Cancelar reserva'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar reserva'));
    await tester.pump();
    await tester.tap(find.text('Sí, cancelar'));
    await tester.pump();
    // El usuario cierra el detalle mientras la API aún responde.
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    expect(find.text('Mis reservas'), findsOneWidget);
    cancelled = true;
    pending.complete(bookingJson(status: 'cancelled'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Historial'));
    await tester.pumpAndSettle();
    expect(find.text('Cancelada'), findsOneWidget);
  });

  testWidgets('al terminar la franja la reserva pasa a Historial', (
    tester,
  ) async {
    final session = FakeSession(Role.customer)
      ..onGet = (path, params) async => bookingsPageJson([
        bookingJson(
          startsAt: '2027-01-04T12:10:00.000Z',
          endsAt: '2027-01-04T12:30:00.000Z',
        ),
      ]);
    var now = fixedNow;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(() => session),
          calendarClockProvider.overrideWithValue(() => now),
        ],
        child: const MaterialApp(home: MyBookingsPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cancha Norte'), findsOneWidget);
    now = DateTime.utc(2027, 1, 4, 12, 31);
    await tester.pump(const Duration(minutes: 31));
    await tester.pumpAndSettle();
    expect(find.text('No tienes reservas próximas.'), findsOneWidget);
    await tester.tap(find.text('Historial'));
    await tester.pumpAndSettle();
    expect(find.text('Cancha Norte'), findsOneWidget);
  });

  testWidgets(
    'no cancela si la reserva inicia mientras el diálogo está abierto',
    (tester) async {
      var now = fixedNow;
      final session = FakeSession(Role.customer)
        ..onGet = (path, params) async => bookingJson(
          startsAt: '2027-01-04T12:10:00.000Z',
          endsAt: '2027-01-04T13:00:00.000Z',
        );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWith(() => session),
            calendarClockProvider.overrideWithValue(() => now),
          ],
          child: const MaterialApp(
            home: BookingDetailPage(bookingId: upcomingId),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Cancelar reserva'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar reserva'));
      await tester.pump();
      now = DateTime.utc(2027, 1, 4, 12, 11);
      await tester.tap(find.text('Sí, cancelar'));
      await tester.pumpAndSettle();
      expect(session.posts, isEmpty);
      expect(
        find.text('La reserva ya comenzó y no se puede cancelar.'),
        findsOneWidget,
      );
      expect(find.text('Cancelar reserva'), findsNothing);
    },
  );

  testWidgets('el detalle oculta cancelar al llegar la hora de inicio', (
    tester,
  ) async {
    var now = fixedNow;
    final session = FakeSession(Role.customer)
      ..onGet = (path, params) async => bookingJson(
        startsAt: '2027-01-04T12:10:00.000Z',
        endsAt: '2027-01-04T13:00:00.000Z',
      );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(() => session),
          calendarClockProvider.overrideWithValue(() => now),
        ],
        child: const MaterialApp(
          home: BookingDetailPage(bookingId: upcomingId),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cancelar reserva'), findsOneWidget);
    now = DateTime.utc(2027, 1, 4, 12, 11);
    await tester.pump(const Duration(minutes: 11));
    await tester.pumpAndSettle();
    expect(find.text('Cancelar reserva'), findsNothing);
  });

  for (final status in [404, 409]) {
    testWidgets(
      'una recarga fallida tras $status muestra aviso, reintento y oculta la reserva anterior',
      (tester) async {
        var calls = 0;
        final session = FakeSession(Role.customer);
        session.onGet = (path, params) async {
          calls++;
          if (calls == 1) return bookingJson();
          if (calls == 2) throw const Failure(Problem.connection);
          return bookingJson(status: 'cancelled');
        };
        session.onPost = (path, body, headers) async {
          throw Failure(Problem.http, status);
        };
        await _pumpDetail(tester, session);
        expect(find.text('Confirmada'), findsOneWidget);
        await tester.ensureVisible(find.text('Cancelar reserva'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancelar reserva'));
        await tester.pump();
        await tester.tap(find.text('Sí, cancelar'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            status == 409
                ? 'La reserva cambió de estado y ya no se puede cancelar.'
                : 'Esa reserva ya no está disponible.',
          ),
          findsOneWidget,
        );
        expect(
          find.text(const Failure(Problem.connection).message),
          findsOneWidget,
        );
        expect(find.text('Reintentar'), findsOneWidget);
        expect(find.text('Sede Norte'), findsNothing);
        expect(find.text('Reserva RES-1001'), findsNothing);
        expect(find.text('Cancelar reserva'), findsNothing);
        expect(find.text('Cancelada'), findsNothing);
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();
        expect(calls, 3);
        expect(find.text('Cancelada'), findsOneWidget);
        expect(find.text('Sede Norte'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'una recarga fallida tras cancelar conserva la reserva cancelada',
    (tester) async {
      var calls = 0;
      final session = FakeSession(Role.customer);
      session.onGet = (path, params) async {
        calls++;
        if (calls == 1) return bookingJson();
        throw const Failure(Problem.connection);
      };
      session.onPost = (path, body, headers) async =>
          bookingJson(status: 'cancelled');
      await _pumpDetail(tester, session);
      expect(find.text('Confirmada'), findsOneWidget);
      await tester.ensureVisible(find.text('Cancelar reserva'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar reserva'));
      await tester.pump();
      await tester.tap(find.text('Sí, cancelar'));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('Cancelada'), findsOneWidget);
      expect(find.text('Reserva RES-1001'), findsOneWidget);
      expect(find.text('Cancelar reserva'), findsNothing);
      expect(find.text('Reintentar'), findsNothing);
      expect(
        find.text(const Failure(Problem.connection).message),
        findsNothing,
      );
    },
  );

  testWidgets(
    'la recarga exitosa tras cancelar usa el detalle con extensiones',
    (tester) async {
      var calls = 0;
      final session = FakeSession(Role.customer);
      session.onGet = (path, params) async {
        calls++;
        if (calls == 1) return bookingJson(extensions: false);
        return bookingJson(
          status: 'cancelled',
          spaceName: 'Cancha Nueva',
          establishmentName: 'Sede Nueva',
        );
      };
      session.onPost = (path, body, headers) async =>
          bookingJson(status: 'cancelled', extensions: false);
      await _pumpDetail(tester, session);
      expect(find.text('Sede de la reserva'), findsOneWidget);
      await tester.ensureVisible(find.text('Cancelar reserva'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar reserva'));
      await tester.pump();
      await tester.tap(find.text('Sí, cancelar'));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.text('Cancha Nueva'), findsOneWidget);
      expect(find.text('Sede Nueva'), findsOneWidget);
      expect(find.text('Sede de la reserva'), findsNothing);
      expect(find.text('Cancelada'), findsOneWidget);
    },
  );

  group('entrada desde el inicio', () {
    Future<void> pumpHome(WidgetTester tester, FakeSession session) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWith(() => session),
            calendarClockProvider.overrideWithValue(() => fixedNow),
          ],
          child: const MaterialApp(home: HomePage()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('el Cliente ve Mis reservas y abre el listado', (tester) async {
      final session = FakeSession(Role.customer)
        ..onGet = (path, params) async => bookingsPageJson([bookingJson()]);
      await pumpHome(tester, session);
      expect(find.byTooltip('Mis reservas'), findsOneWidget);
      await tester.tap(find.byTooltip('Mis reservas'));
      await tester.pumpAndSettle();
      expect(find.text('Mis reservas'), findsOneWidget);
      expect(find.text('Cancha Norte'), findsOneWidget);
    });

    testWidgets('un rol operativo no ve Mis reservas', (tester) async {
      await pumpHome(tester, FakeSession(Role.staff));
      expect(find.byTooltip('Mis reservas'), findsNothing);
    });
  });

  group('pago desde el detalle', () {
    testWidgets('abre la vista de pago y refresca el detalle al volver', (
      tester,
    ) async {
      var reloaded = false;
      final session = FakeSession(Role.customer)
        ..onGet = (path, params) async => bookingJson(
          publicCode: reloaded ? 'RES-2002' : 'RES-1001',
          spaceName: reloaded ? 'Cancha Sur' : 'Cancha Norte',
          status: 'pending_payment',
          paymentMethod: 'card',
          paymentStatus: 'pending',
          establishmentSlug: 'sede-norte',
          spaceSlug: 'cancha-norte',
        );
      await _pumpDetail(tester, session);
      expect(find.text('Pagar reserva'), findsOneWidget);
      await tester.ensureVisible(find.text('Pagar reserva'));
      await tester.tap(find.text('Pagar reserva'));
      await tester.pumpAndSettle();
      expect(find.text('Pago de la reserva'), findsOneWidget);
      expect(find.text('Pago con tarjeta'), findsOneWidget);
      expect(find.text('Abrir enlace de pago'), findsOneWidget);
      final beforeReturn = session.gets
          .where((request) => request.path == detailPath)
          .length;
      reloaded = true;
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();
      final afterReturn = session.gets
          .where((request) => request.path == detailPath)
          .length;
      expect(afterReturn, greaterThan(beforeReturn));
      expect(find.text('RES-2002'), findsOneWidget);
      expect(find.text('Cancha Sur'), findsOneWidget);
    });

    testWidgets('sin extensión de sede abre el pago con los respaldos', (
      tester,
    ) async {
      final session = FakeSession(Role.customer)
        ..onGet = (path, params) async => bookingJson(
          status: 'pending_payment',
          paymentMethod: 'card',
          paymentStatus: 'pending',
          extensions: false,
        );
      await _pumpDetail(tester, session);
      await tester.ensureVisible(find.text('Pagar reserva'));
      await tester.tap(find.text('Pagar reserva'));
      await tester.pumpAndSettle();
      expect(find.text('Pago de la reserva'), findsOneWidget);
      expect(find.text('Sede de la reserva'), findsOneWidget);
      expect(find.text('Cancha'), findsWidgets);
      expect(find.text('Abrir enlace de pago'), findsOneWidget);
    });
  });
}
