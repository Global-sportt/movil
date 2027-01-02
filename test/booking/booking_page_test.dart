import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/auth/session_repository.dart';
import 'package:movil/features/auth/session_view_model.dart';
import 'package:movil/features/booking/booking_confirmation_page.dart';
import 'package:movil/features/booking/booking_page.dart';
import 'package:movil/features/booking/booking_repository.dart';
import 'package:movil/features/discovery/courts_section.dart';
import 'package:movil/features/discovery/venue_page.dart';

import 'mocks/booking_mock.dart';

Future<void> _pumpBooking(
  WidgetTester tester, {
  required BookingApiMock api,
  required FakeSession session,
  BookingPaymentMethod? initialMethod,
  DateTime? previousStartsAt,
  DateTime? previousEndsAt,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiProvider.overrideWithValue(api.api),
        sessionProvider.overrideWith(() => session),
        calendarClockProvider.overrideWithValue(() => fixedNow),
      ],
      child: MaterialApp(
        home: BookingPage(
          slug: bookingSlug,
          spaceId: bookingSpaceId,
          spaceName: bookingSpaceName,
          venueName: bookingVenueName,
          initialMethod: initialMethod,
          previousStartsAt: previousStartsAt,
          previousEndsAt: previousEndsAt,
        ),
      ),
    ),
  );
}

ValueKey<String> _dayKey(String date) => ValueKey('booking-day-$date');
ValueKey<String> _slotKey(String date, int hour) =>
    ValueKey('booking-slot-${slotInstant(date, hour)}');

void main() {
  testWidgets(
    'muestra sede, cancha, fecha de hoy y franjas libres con precio',
    (tester) async {
      final api = BookingApiMock();
      final session = FakeSession(Role.customer);
      await _pumpBooking(tester, api: api, session: session);
      await tester.pumpAndSettle();
      expect(find.text(bookingVenueName), findsOneWidget);
      expect(find.text(bookingSpaceName), findsOneWidget);
      expect(find.text('Elige la fecha'), findsOneWidget);
      final request = api.availabilityRequests().single;
      expect(request.path, 'public/establishments/$bookingSlug/availability');
      expect(request.queryParameters, {
        'date': todayDate,
        'spaceId': bookingSpaceId,
      });
      expect(find.byTooltip('Con horarios'), findsOneWidget);
      expect(find.byTooltip('Por consultar'), findsNWidgets(60));
      expect(find.text('10:00 – 11:00'), findsOneWidget);
      expect(find.text('COP 45.000'), findsOneWidget);
      expect(find.text('Efectivo'), findsOneWidget);
      expect(find.text('Transferencia'), findsOneWidget);
    },
  );

  testWidgets('cambia de fecha conservando cancha, sede y spaceId', (
    tester,
  ) async {
    final api = BookingApiMock();
    api.dayResponses[nextDate] = () async => dayJson(
      nextDate,
      slots: [
        slotJson(nextDate, hour: 16),
        slotJson(nextDate, hour: 17, priceMinor: '60000'),
      ],
    );
    final session = FakeSession(Role.customer);
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    expect(find.text('10:00 – 11:00'), findsOneWidget);
    await tester.tap(find.byKey(_dayKey(nextDate)));
    await tester.pumpAndSettle();
    expect(api.availabilityRequests(), hasLength(2));
    expect(api.availabilityRequests().last.queryParameters, {
      'date': nextDate,
      'spaceId': bookingSpaceId,
    });
    expect(find.text(bookingVenueName), findsOneWidget);
    expect(find.text(bookingSpaceName), findsOneWidget);
    expect(find.text('10:00 – 11:00'), findsNothing);
    expect(find.text('11:00 – 12:00'), findsOneWidget);
    expect(find.text('12:00 – 13:00'), findsOneWidget);
    expect(find.text('COP 60.000'), findsOneWidget);
    expect(find.byTooltip('Con horarios'), findsNWidgets(2));
    expect(find.byTooltip('Por consultar'), findsNWidgets(59));
  });

  testWidgets('un día sin franjas libres queda Sin horarios y lo avisa', (
    tester,
  ) async {
    final api = BookingApiMock();
    api.dayResponses[nextDate] = () async =>
        dayJson(nextDate, slots: [slotJson(nextDate, available: false)]);
    final session = FakeSession(Role.customer);
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_dayKey(nextDate)));
    await tester.pumpAndSettle();
    expect(
      find.text('No quedan horarios disponibles para esta fecha.'),
      findsOneWidget,
    );
    expect(find.text('Elegir otra fecha'), findsOneWidget);
    expect(find.byTooltip('Sin horarios'), findsOneWidget);
    expect(find.text('COP 45.000'), findsNothing);
  });

  testWidgets('una respuesta tardía no reemplaza los horarios del día actual', (
    tester,
  ) async {
    final api = BookingApiMock();
    final slowDay = Completer<Json>();
    api.dayResponses[todayDate] = () => slowDay.future;
    api.dayResponses[nextDate] = () async =>
        dayJson(nextDate, slots: [slotJson(nextDate, hour: 16)]);
    final session = FakeSession(Role.customer);
    await _pumpBooking(tester, api: api, session: session);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byKey(_dayKey(nextDate)));
    await tester.pumpAndSettle();
    expect(find.text('11:00 – 12:00'), findsOneWidget);
    slowDay.complete(dayJson(todayDate));
    await tester.pumpAndSettle();
    expect(find.text('11:00 – 12:00'), findsOneWidget);
    expect(find.text('10:00 – 11:00'), findsNothing);
  });

  testWidgets('muestra el error de disponibilidad y permite reintentar', (
    tester,
  ) async {
    final api = BookingApiMock()..failingDays.add(todayDate);
    final session = FakeSession(Role.customer);
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    expect(
      find.text(const Failure(Problem.connection).message),
      findsOneWidget,
    );
    api.failingDays.clear();
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('10:00 – 11:00'), findsOneWidget);
    expect(api.availabilityRequests(), hasLength(2));
  });

  testWidgets('solo el Cliente puede reservar desde la app', (tester) async {
    final api = BookingApiMock();
    final session = FakeSession(Role.staff);
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    expect(
      find.text('Solo el Cliente puede reservar desde la app.'),
      findsOneWidget,
    );
    expect(find.text('Confirmar reserva'), findsNothing);
    expect(api.availabilityRequests(), isEmpty);
  });

  testWidgets('crea la reserva y muestra la confirmación con el estado', (
    tester,
  ) async {
    final api = BookingApiMock();
    final session = FakeSession(Role.customer)
      ..onPost = (path, body, headers) async => bookingJson(
        id: 'booking-9',
        publicCode: 'RES-0009',
        paymentMethod: 'transfer',
      );
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_slotKey(todayDate, 15)));
    await tester.pump();
    await tester.tap(find.text('Transferencia'));
    await tester.pump();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(session.posts.single.path, 'bookings');
    expect(session.posts.single.body, {
      'spaceId': bookingSpaceId,
      'startsAt': slotInstant(todayDate, 15),
      'endsAt': slotInstant(todayDate, 16),
      'paymentMethod': 'transfer',
    });
    final key = session.posts.single.headers?['Idempotency-Key'];
    expect(
      RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      ).hasMatch(key ?? ''),
      isTrue,
    );
    expect(find.text('Reserva confirmada'), findsOneWidget);
    expect(find.text('RES-0009'), findsOneWidget);
    expect(find.text(bookingVenueName), findsOneWidget);
    expect(find.text(bookingSpaceName), findsOneWidget);
    expect(find.text('Transferencia'), findsOneWidget);
    expect(find.text('10:00 – 11:00'), findsOneWidget);
    expect(find.text('COP 45.000'), findsOneWidget);
    expect(find.text('lun 4 ene 2027'), findsOneWidget);
  });

  testWidgets('un fallo de red conserva la clave al reintentar la solicitud', (
    tester,
  ) async {
    final api = BookingApiMock();
    var attempts = 0;
    final session = FakeSession(Role.customer)
      ..onPost = (path, body, headers) async {
        attempts++;
        if (attempts == 1) throw const Failure(Problem.connection);
        return bookingJson();
      }
      ..onGet = (path, params) async => {
        'items': <Json>[],
        'nextCursor': null,
        'hasMore': false,
      };
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_slotKey(todayDate, 15)));
    await tester.pump();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(
      find.text(const Failure(Problem.connection).message),
      findsOneWidget,
    );
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(session.gets.single.path, 'me/bookings');
    expect(session.posts, hasLength(2));
    expect(session.posts[0].body, session.posts[1].body);
    expect(session.posts[0].headers, session.posts[1].headers);
    expect(find.text('Reserva confirmada'), findsOneWidget);
  });

  testWidgets('elegir otra franja después de un fallo genera clave nueva', (
    tester,
  ) async {
    final api = BookingApiMock();
    api.dayResponses[todayDate] = () async => dayJson(
      todayDate,
      slots: [slotJson(todayDate, hour: 15), slotJson(todayDate, hour: 18)],
    );
    var attempts = 0;
    final session = FakeSession(Role.customer)
      ..onPost = (path, body, headers) async {
        attempts++;
        if (attempts == 1) throw const Failure(Problem.connection);
        return bookingJson();
      }
      ..onGet = (path, params) async => {
        'items': <Json>[],
        'nextCursor': null,
        'hasMore': false,
      };
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_slotKey(todayDate, 15)));
    await tester.pump();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_slotKey(todayDate, 18)));
    await tester.pumpAndSettle();
    expect(session.gets.single.path, 'me/bookings');
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(session.posts, hasLength(2));
    expect(session.posts[1].body['startsAt'], slotInstant(todayDate, 18));
    expect(
      session.posts[1].headers?['Idempotency-Key'],
      isNot(session.posts[0].headers?['Idempotency-Key']),
    );
  });

  testWidgets(
    'SLOT_TAKEN avisa, limpia la franja y renueva la disponibilidad',
    (tester) async {
      final api = BookingApiMock();
      var attempts = 0;
      final session = FakeSession(Role.customer)
        ..onPost = (path, body, headers) async {
          attempts++;
          if (attempts == 1) {
            api.dayResponses[todayDate] = () async =>
                dayJson(todayDate, slots: [slotJson(todayDate, hour: 18)]);
            throw const Failure(Problem.http, 409, 'SLOT_TAKEN');
          }
          return bookingJson(
            startsAt: slotInstant(todayDate, 18),
            endsAt: slotInstant(todayDate, 19),
          );
        };
      await _pumpBooking(tester, api: api, session: session);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_slotKey(todayDate, 15)));
      await tester.pump();
      await tester.tap(find.text('Confirmar reserva'));
      await tester.pumpAndSettle();
      expect(
        find.text('Esa franja ya no está disponible. Elige otro horario.'),
        findsOneWidget,
      );
      expect(api.availabilityRequests(), hasLength(2));
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Confirmar reserva'),
            )
            .onPressed,
        isNull,
      );
      expect(find.byKey(_slotKey(todayDate, 15)), findsNothing);
      expect(find.byKey(_slotKey(todayDate, 18)), findsOneWidget);
      await tester.tap(find.byKey(_slotKey(todayDate, 18)));
      await tester.pump();
      await tester.tap(find.text('Confirmar reserva'));
      await tester.pumpAndSettle();
      expect(session.posts, hasLength(2));
      expect(
        session.posts[1].headers?['Idempotency-Key'],
        isNot(session.posts[0].headers?['Idempotency-Key']),
      );
      expect(find.text('Reserva confirmada'), findsOneWidget);
    },
  );

  testWidgets(
    'IDEMPOTENCY_KEY_REUSED recupera la reserva previa sin duplicar',
    (tester) async {
      final api = BookingApiMock();
      final session = FakeSession(Role.customer)
        ..onPost = (path, body, headers) async {
          throw const Failure(Problem.http, 409, 'IDEMPOTENCY_KEY_REUSED');
        }
        ..onGet = (path, params) async => {
          'items': [bookingJson(id: 'previa', publicCode: 'RES-0007')],
          'nextCursor': null,
          'hasMore': false,
        };
      await _pumpBooking(tester, api: api, session: session);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_slotKey(todayDate, 15)));
      await tester.pump();
      await tester.tap(find.text('Confirmar reserva'));
      await tester.pumpAndSettle();
      expect(session.posts, hasLength(1));
      expect(session.gets.single.path, 'me/bookings');
      expect(find.text('Reserva confirmada'), findsOneWidget);
      expect(find.text('RES-0007'), findsOneWidget);
    },
  );

  testWidgets('IDEMPOTENCY_KEY_REUSED sin coincidencia conserva la clave', (
    tester,
  ) async {
    final api = BookingApiMock();
    var attempts = 0;
    final session = FakeSession(Role.customer)
      ..onPost = (path, body, headers) async {
        attempts++;
        if (attempts == 1) {
          throw const Failure(Problem.http, 409, 'IDEMPOTENCY_KEY_REUSED');
        }
        return bookingJson(id: 'despues', publicCode: 'RES-0008');
      }
      ..onGet = (path, params) async => {
        'items': <Json>[],
        'nextCursor': null,
        'hasMore': false,
      };
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_slotKey(todayDate, 15)));
    await tester.pump();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(session.posts, hasLength(1));
    expect(
      find.textContaining('Ya registramos un intento con estos datos'),
      findsOneWidget,
    );
    expect(session.gets.single.path, 'me/bookings');
    await tester.ensureVisible(find.text('Confirmar reserva'));
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(session.posts, hasLength(2));
    expect(
      session.posts[1].headers?['Idempotency-Key'],
      session.posts[0].headers?['Idempotency-Key'],
    );
    expect(session.gets, hasLength(2));
    expect(find.text('Reserva confirmada'), findsOneWidget);
    expect(find.text('RES-0008'), findsOneWidget);
  });

  testWidgets('abre en la fecha consultada y con el horizonte de la ficha', (
    tester,
  ) async {
    final api = BookingApiMock();
    api.dayResponses['2027-01-09'] = () async =>
        dayJson('2027-01-09', slots: [slotJson('2027-01-09', hour: 16)]);
    final session = FakeSession(Role.customer);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiProvider.overrideWithValue(api.api),
          sessionProvider.overrideWith(() => session),
          calendarClockProvider.overrideWithValue(() => fixedNow),
        ],
        child: MaterialApp(
          home: BookingPage(
            slug: bookingSlug,
            spaceId: bookingSpaceId,
            spaceName: bookingSpaceName,
            venueName: bookingVenueName,
            initialDate: DateTime(2027, 1, 9),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(api.availabilityRequests().single.queryParameters, {
      'date': '2027-01-09',
      'spaceId': bookingSpaceId,
    });
    expect(find.text('11:00 – 12:00'), findsOneWidget);
    expect(find.byKey(_dayKey('2027-03-05')), findsOneWidget);
    expect(find.byKey(_dayKey('2027-03-06')), findsNothing);
  });

  testWidgets('un 5xx conserva la clave y comprueba la reserva al reintentar', (
    tester,
  ) async {
    final api = BookingApiMock();
    var attempts = 0;
    final session = FakeSession(Role.customer)
      ..onPost = (path, body, headers) async {
        attempts++;
        if (attempts == 1) throw const Failure(Problem.http, 503);
        return bookingJson(id: 'booking-5', publicCode: 'RES-0005');
      }
      ..onGet = (path, params) async => {
        'items': <Json>[],
        'nextCursor': null,
        'hasMore': false,
      };
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_slotKey(todayDate, 15)));
    await tester.pump();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(find.text(const Failure(Problem.http, 503).message), findsOneWidget);
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(session.gets.single.path, 'me/bookings');
    expect(session.posts, hasLength(2));
    expect(session.posts[0].headers, session.posts[1].headers);
    expect(find.text('Reserva confirmada'), findsOneWidget);
    expect(find.text('RES-0005'), findsOneWidget);
  });

  testWidgets('una respuesta ilegible muestra la reserva ya creada', (
    tester,
  ) async {
    final api = BookingApiMock();
    final session = FakeSession(Role.customer)
      ..onPost = (path, body, headers) async {
        final data = bookingJson();
        data.remove('publicCode');
        return data;
      }
      ..onGet = (path, params) async => {
        'items': [bookingJson(id: 'previa', publicCode: 'RES-0007')],
        'nextCursor': null,
        'hasMore': false,
      };
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_slotKey(todayDate, 15)));
    await tester.pump();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(
      find.text(const Failure(Problem.invalidData).message),
      findsOneWidget,
    );
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(session.posts, hasLength(1));
    expect(session.gets.single.path, 'me/bookings');
    expect(find.text('Reserva confirmada'), findsOneWidget);
    expect(find.text('RES-0007'), findsOneWidget);
  });

  testWidgets('al cambiar el día la fecha base se actualiza al reanudar', (
    tester,
  ) async {
    final api = BookingApiMock();
    var now = fixedNow;
    final session = FakeSession(Role.customer);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiProvider.overrideWithValue(api.api),
          sessionProvider.overrideWith(() => session),
          calendarClockProvider.overrideWithValue(() => now),
        ],
        child: const MaterialApp(
          home: BookingPage(
            slug: bookingSlug,
            spaceId: bookingSpaceId,
            spaceName: bookingSpaceName,
            venueName: bookingVenueName,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      api.availabilityRequests().single.queryParameters['date'],
      todayDate,
    );
    now = DateTime(2027, 1, 5, 9);
    api.dayResponses[nextDate] = () async =>
        dayJson(nextDate, slots: [slotJson(nextDate, hour: 16)]);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(api.availabilityRequests().last.queryParameters, {
      'date': nextDate,
      'spaceId': bookingSpaceId,
    });
    expect(find.byKey(_dayKey(todayDate)), findsNothing);
    expect(find.text('11:00 – 12:00'), findsOneWidget);
  });

  testWidgets('un intento incierto se reconcilia antes de cambiar de franja', (
    tester,
  ) async {
    final api = BookingApiMock();
    api.dayResponses[todayDate] = () async => dayJson(
      todayDate,
      slots: [slotJson(todayDate, hour: 15), slotJson(todayDate, hour: 18)],
    );
    final session = FakeSession(Role.customer)
      ..onPost = (path, body, headers) async {
        throw const Failure(Problem.timeout);
      }
      ..onGet = (path, params) async => {
        'items': [bookingJson(id: 'previa', publicCode: 'RES-0007')],
        'nextCursor': null,
        'hasMore': false,
      };
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_slotKey(todayDate, 15)));
    await tester.pump();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(find.text(const Failure(Problem.timeout).message), findsOneWidget);
    await tester.tap(find.byKey(_slotKey(todayDate, 18)));
    await tester.pumpAndSettle();
    expect(session.gets.single.path, 'me/bookings');
    expect(session.posts, hasLength(1));
    expect(find.text('Reserva confirmada'), findsOneWidget);
    expect(find.text('RES-0007'), findsOneWidget);
  });

  testWidgets('la reserva recuperada conserva la zona del intento', (
    tester,
  ) async {
    final api = BookingApiMock();
    api.dayResponses[todayDate] = () async => dayJson(
      todayDate,
      slots: [slotJson(todayDate, hour: 15), slotJson(todayDate, hour: 18)],
    );
    // La fecha nueva queda cargando: su disponibilidad no tiene zona todavía.
    final slowNextDay = Completer<Json>();
    api.dayResponses[nextDate] = () => slowNextDay.future;
    final session = FakeSession(Role.customer)
      ..onPost = (path, body, headers) async {
        throw const Failure(Problem.timeout);
      }
      ..onGet = (path, params) async => {
        'items': [bookingJson(id: 'previa', publicCode: 'RES-0007')],
        'nextCursor': null,
        'hasMore': false,
      };
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_slotKey(todayDate, 15)));
    await tester.pump();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(find.text(const Failure(Problem.timeout).message), findsOneWidget);

    await tester.tap(find.byKey(_dayKey(nextDate)));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // Cambiar el medio reconcilia el intento; la reserva recuperada se muestra
    // con la zona del establecimiento guardada al crear el intento.
    await tester.tap(find.text('Transferencia'));
    await tester.pumpAndSettle();

    expect(find.text('Reserva confirmada'), findsOneWidget);
    expect(
      tester
          .widget<BookingConfirmationPage>(find.byType(BookingConfirmationPage))
          .timezone,
      bookingTimezone,
    );
    slowNextDay.complete(dayJson(nextDate));
  });

  testWidgets('sin reserva previa el intento incierto se descarta al cambiar', (
    tester,
  ) async {
    final api = BookingApiMock();
    api.dayResponses[todayDate] = () async => dayJson(
      todayDate,
      slots: [slotJson(todayDate, hour: 15), slotJson(todayDate, hour: 18)],
    );
    var attempts = 0;
    final session = FakeSession(Role.customer)
      ..onPost = (path, body, headers) async {
        attempts++;
        if (attempts == 1) throw const Failure(Problem.timeout);
        return bookingJson(
          id: 'booking-18',
          publicCode: 'RES-0018',
          startsAt: slotInstant(todayDate, 18),
          endsAt: slotInstant(todayDate, 19),
        );
      }
      ..onGet = (path, params) async => {
        'items': <Json>[],
        'nextCursor': null,
        'hasMore': false,
      };
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_slotKey(todayDate, 15)));
    await tester.pump();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_slotKey(todayDate, 18)));
    await tester.pumpAndSettle();
    expect(find.text(const Failure(Problem.timeout).message), findsNothing);
    expect(session.gets, hasLength(1));
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(session.posts, hasLength(2));
    expect(
      session.posts[1].headers?['Idempotency-Key'],
      isNot(session.posts[0].headers?['Idempotency-Key']),
    );
    expect(session.posts[1].body['startsAt'], slotInstant(todayDate, 18));
    expect(session.gets, hasLength(1));
    expect(find.text('Reserva confirmada'), findsOneWidget);
    expect(find.text('RES-0018'), findsOneWidget);
  });

  testWidgets('tocar la misma franja del intento incierto conserva la clave', (
    tester,
  ) async {
    final api = BookingApiMock();
    var attempts = 0;
    final session = FakeSession(Role.customer)
      ..onPost = (path, body, headers) async {
        attempts++;
        if (attempts == 1) throw const Failure(Problem.timeout);
        return bookingJson(id: 'booking-k', publicCode: 'RES-0004');
      }
      ..onGet = (path, params) async => {
        'items': <Json>[],
        'nextCursor': null,
        'hasMore': false,
      };
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_slotKey(todayDate, 15)));
    await tester.pump();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(session.posts, hasLength(1));

    // Volver a tocar la misma franja no reconcilia ni descarta el intento: la
    // clave se conserva para el reintento.
    await tester.tap(find.byKey(_slotKey(todayDate, 15)));
    await tester.pumpAndSettle();
    expect(session.gets, isEmpty);

    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(session.gets, hasLength(1));
    expect(session.posts, hasLength(2));
    expect(
      session.posts[1].headers?['Idempotency-Key'],
      session.posts[0].headers?['Idempotency-Key'],
    );
    expect(find.text('Reserva confirmada'), findsOneWidget);
    expect(find.text('RES-0004'), findsOneWidget);
  });

  testWidgets('la reconciliación recorre la paginación y recupera la reserva', (
    tester,
  ) async {
    final api = BookingApiMock();
    api.dayResponses[todayDate] = () async => dayJson(
      todayDate,
      slots: [slotJson(todayDate, hour: 15), slotJson(todayDate, hour: 18)],
    );
    final session = FakeSession(Role.customer)
      ..onPost = (path, body, headers) async {
        throw const Failure(Problem.timeout);
      }
      ..onGet = (path, params) async {
        if (params?['cursor'] == 'pagina-2') {
          return {
            'items': [bookingJson(id: 'previa', publicCode: 'RES-0007')],
            'nextCursor': null,
            'hasMore': false,
          };
        }
        return {
          'items': [
            bookingJson(
              id: 'otra',
              startsAt: '2027-01-04T17:00:00.000Z',
              endsAt: '2027-01-04T18:00:00.000Z',
            ),
          ],
          'nextCursor': 'pagina-2',
          'hasMore': true,
        };
      };
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_slotKey(todayDate, 15)));
    await tester.pump();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(_slotKey(todayDate, 18)));
    await tester.pumpAndSettle();
    expect(session.gets, hasLength(2));
    expect(session.gets[1].params, {'limit': 20, 'cursor': 'pagina-2'});
    expect(session.posts, hasLength(1));
    expect(find.text('Reserva confirmada'), findsOneWidget);
    expect(find.text('RES-0007'), findsOneWidget);
  });

  testWidgets('una página sin hasMore válido conserva el intento y la clave', (
    tester,
  ) async {
    final api = BookingApiMock();
    api.dayResponses[todayDate] = () async => dayJson(
      todayDate,
      slots: [slotJson(todayDate, hour: 15), slotJson(todayDate, hour: 18)],
    );
    var attempts = 0;
    var pages = 0;
    final session = FakeSession(Role.customer)
      ..onPost = (path, body, headers) async {
        attempts++;
        if (attempts == 1) throw const Failure(Problem.timeout);
        return bookingJson(id: 'booking-h', publicCode: 'RES-0006');
      }
      ..onGet = (path, params) async {
        pages++;
        // Primera búsqueda: página paginada sin `hasMore` válido.
        if (pages == 1) return {'items': <Json>[]};
        return {'items': <Json>[], 'nextCursor': null, 'hasMore': false};
      };
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_slotKey(todayDate, 15)));
    await tester.pump();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(session.posts, hasLength(1));

    // Reconciliar con esa página no confirma el final de la búsqueda: la
    // franja no cambia y el intento sigue vivo.
    await tester.tap(find.byKey(_slotKey(todayDate, 18)));
    await tester.pumpAndSettle();
    expect(session.gets, hasLength(1));
    expect(
      find.text(const Failure(Problem.invalidData).message),
      findsOneWidget,
    );
    expect(session.posts, hasLength(1));

    // El reintento conserva la clave del intento previo.
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(session.gets, hasLength(2));
    expect(session.posts, hasLength(2));
    expect(
      session.posts[1].headers?['Idempotency-Key'],
      session.posts[0].headers?['Idempotency-Key'],
    );
    expect(session.posts[1].body['startsAt'], slotInstant(todayDate, 15));
    expect(find.text('Reserva confirmada'), findsOneWidget);
    expect(find.text('RES-0006'), findsOneWidget);
  });

  testWidgets(
    'SLOT_TAKEN de la fecha del intento no se atribuye al día visible',
    (tester) async {
      final api = BookingApiMock();
      api.dayResponses[nextDate] = () async =>
          dayJson(nextDate, slots: [slotJson(nextDate, hour: 16)]);
      final pending = Completer<Json>();
      final session = FakeSession(Role.customer)
        ..onPost = (path, body, headers) => pending.future;
      await _pumpBooking(tester, api: api, session: session);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_slotKey(todayDate, 15)));
      await tester.pump();
      await tester.tap(find.text('Confirmar reserva'));
      await tester.pump();
      await tester.tap(find.byKey(_dayKey(nextDate)));
      await tester.pumpAndSettle();
      expect(find.text('11:00 – 12:00'), findsOneWidget);
      pending.completeError(const Failure(Problem.http, 409, 'SLOT_TAKEN'));
      await tester.pumpAndSettle();
      expect(
        find.text('Esa franja ya no está disponible. Elige otro horario.'),
        findsNothing,
      );
      await tester.tap(find.byKey(_dayKey(todayDate)));
      await tester.pumpAndSettle();
      final todayRequests = [
        for (final request in api.availabilityRequests())
          if (request.queryParameters['date'] == todayDate) request,
      ];
      expect(todayRequests, hasLength(2));
      expect(find.text('10:00 – 11:00'), findsOneWidget);
    },
  );

  testWidgets('una franja no se selecciona si el día cambia al reconciliar', (
    tester,
  ) async {
    final api = BookingApiMock();
    api.dayResponses[todayDate] = () async => dayJson(
      todayDate,
      slots: [slotJson(todayDate, hour: 15), slotJson(todayDate, hour: 18)],
    );
    api.dayResponses[nextDate] = () async =>
        dayJson(nextDate, slots: [slotJson(nextDate, hour: 16)]);
    final pendingLookup = Completer<Json>();
    var posts = 0;
    final session = FakeSession(Role.customer)
      ..onPost = (path, body, headers) async {
        posts++;
        if (posts == 1) throw const Failure(Problem.timeout);
        return bookingJson();
      }
      ..onGet = (path, params) => pendingLookup.future;
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_slotKey(todayDate, 15)));
    await tester.pump();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    // La reconciliación queda pendiente al tocar otra franja del día actual.
    await tester.tap(find.byKey(_slotKey(todayDate, 18)));
    await tester.pump();
    // Mientras espera, el Cliente cambia al día siguiente.
    await tester.tap(find.byKey(_dayKey(nextDate)));
    await tester.pumpAndSettle();
    expect(find.text('11:00 – 12:00'), findsOneWidget);
    pendingLookup.complete({
      'items': <Json>[],
      'nextCursor': null,
      'hasMore': false,
    });
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Confirmar reserva'),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('la conexión perdida conserva el intento incierto previo', (
    tester,
  ) async {
    final api = BookingApiMock();
    var posts = 0;
    var lookups = 0;
    final session = FakeSession(Role.customer)
      ..onPost = (path, body, headers) async {
        posts++;
        if (posts == 1) throw const Failure(Problem.timeout);
        if (posts == 2) throw const Failure(Problem.connection);
        return bookingJson(id: 'booking-c', publicCode: 'RES-0003');
      }
      ..onGet = (path, params) async {
        lookups++;
        if (lookups == 1) throw const Failure(Problem.connection);
        return {'items': <Json>[], 'nextCursor': null, 'hasMore': false};
      };
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_slotKey(todayDate, 15)));
    await tester.pump();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(lookups, 1);
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(lookups, 2);
    expect(session.posts, hasLength(3));
    expect(
      session.posts[2].headers?['Idempotency-Key'],
      session.posts[0].headers?['Idempotency-Key'],
    );
    expect(find.text('Reserva confirmada'), findsOneWidget);
  });

  testWidgets('un 4xx del reintento conserva la clave del intento incierto', (
    tester,
  ) async {
    final api = BookingApiMock();
    var posts = 0;
    final session = FakeSession(Role.customer)
      ..onPost = (path, body, headers) async {
        posts++;
        if (posts == 1) throw const Failure(Problem.timeout);
        if (posts == 2) throw const Failure(Problem.http, 403);
        return bookingJson(id: 'booking-k', publicCode: 'RES-0004');
      }
      ..onGet = (path, params) async => {
        'items': <Json>[],
        'nextCursor': null,
        'hasMore': false,
      };
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_slotKey(todayDate, 15)));
    await tester.pump();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(session.posts, hasLength(3));
    expect(session.gets, hasLength(2));
    expect(
      session.posts[2].headers?['Idempotency-Key'],
      session.posts[0].headers?['Idempotency-Key'],
    );
    expect(find.text('Reserva confirmada'), findsOneWidget);
  });

  testWidgets(
    'no reenvía la franja previa si el día cambia al buscar el intento',
    (tester) async {
      final api = BookingApiMock();
      api.dayResponses[nextDate] = () async =>
          dayJson(nextDate, slots: [slotJson(nextDate, hour: 16)]);
      final lookup = Completer<Json>();
      var posts = 0;
      final session = FakeSession(Role.customer)
        ..onPost = (path, body, headers) async {
          posts++;
          throw const Failure(Problem.timeout);
        }
        ..onGet = (path, params) => lookup.future;
      await _pumpBooking(tester, api: api, session: session);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_slotKey(todayDate, 15)));
      await tester.pump();
      await tester.tap(find.text('Confirmar reserva'));
      await tester.pumpAndSettle();
      expect(posts, 1);
      // Reintento del mismo intento incierto: queda esperando findAttempt.
      await tester.tap(find.text('Confirmar reserva'));
      await tester.pump();
      // Mientras espera, el Cliente cambia al día siguiente.
      await tester.tap(find.byKey(_dayKey(nextDate)));
      await tester.pumpAndSettle();
      expect(find.text('11:00 – 12:00'), findsOneWidget);
      lookup.complete({
        'items': <Json>[],
        'nextCursor': null,
        'hasMore': false,
      });
      await tester.pumpAndSettle();
      expect(posts, 1);
      expect(session.gets.single.path, 'me/bookings');
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Confirmar reserva'),
            )
            .onPressed,
        isNull,
      );
    },
  );

  group('entrada desde la sede', () {
    Future<void> pumpVenue(
      WidgetTester tester,
      FakeSession session, {
      BookingApiMock? api,
    }) async {
      final mock = api ?? BookingApiMock();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiProvider.overrideWithValue(mock.api),
            sessionProvider.overrideWith(() => session),
            calendarClockProvider.overrideWithValue(() => fixedNow),
          ],
          child: const MaterialApp(home: VenuePage(slug: bookingSlug)),
        ),
      );
    }

    testWidgets('el Cliente ve Reservar por cancha y abre Nueva reserva', (
      tester,
    ) async {
      await pumpVenue(tester, FakeSession(Role.customer));
      await tester.pumpAndSettle();
      expect(find.text('Reservar'), findsOneWidget);
      await tester.tap(find.text('Reservar'));
      await tester.pumpAndSettle();
      expect(find.text('Nueva reserva'), findsOneWidget);
      expect(find.text(bookingVenueName), findsOneWidget);
      expect(find.text(bookingSpaceName), findsOneWidget);
      expect(find.text('Elige la fecha'), findsOneWidget);
    });

    testWidgets('un rol operativo no ve Reservar en la sede', (tester) async {
      await pumpVenue(tester, FakeSession(Role.staff));
      await tester.pumpAndSettle();
      expect(find.text(bookingSpaceName), findsOneWidget);
      expect(find.text('Reservar'), findsNothing);
    });

    testWidgets('al volver de reservar la ficha renueva la disponibilidad', (
      tester,
    ) async {
      final api = BookingApiMock();
      var booked = false;
      api.dayResponses[todayDate] = () async => dayJson(
        todayDate,
        slots: [slotJson(todayDate, hour: 15, available: !booked)],
      );
      final session = FakeSession(Role.customer)
        ..onPost = (path, body, headers) async {
          booked = true;
          return bookingJson();
        };
      await pumpVenue(tester, session, api: api);
      await tester.pumpAndSettle();
      expect(find.text('10:00 – 11:00'), findsOneWidget);
      expect(find.text('No disponible'), findsNothing);
      await tester.tap(find.text('Reservar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_slotKey(todayDate, 15)));
      await tester.pump();
      await tester.tap(find.text('Confirmar reserva'));
      await tester.pumpAndSettle();
      expect(find.text('Reserva confirmada'), findsOneWidget);
      await tester.ensureVisible(find.text('Listo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Listo'));
      await tester.pumpAndSettle();
      expect(find.text('Canchas'), findsOneWidget);
      expect(find.text('No disponible'), findsOneWidget);
      expect(api.availabilityRequests().length, greaterThanOrEqualTo(3));
    });
  });

  testWidgets('crea con tarjeta, muestra pendiente y abre la vista de pago', (
    tester,
  ) async {
    const cardBookingId = '11111111-1111-4111-8111-111111111111';
    final api = BookingApiMock();
    final detail = {
      'id': cardBookingId,
      'publicCode': 'RES-0010',
      'establishmentId': 'est-1',
      'spaceId': bookingSpaceId,
      'playerId': 'user-1',
      'createdByUserId': 'user-1',
      'status': 'pending_payment',
      'paymentMethod': 'card',
      'totalMinor': '45000',
      'currency': 'COP',
      'startsAt': slotInstant(todayDate, 15),
      'endsAt': slotInstant(todayDate, 16),
      'expiresAt': '2027-01-05T00:00:00.000Z',
      'createdAt': '2027-01-04T10:00:00.000Z',
      'updatedAt': '2027-01-04T10:00:00.000Z',
      'establishment': {
        'id': 'est-1',
        'name': bookingVenueName,
        'timezone': bookingTimezone,
        'slug': bookingSlug,
      },
      'space': {'id': bookingSpaceId, 'name': bookingSpaceName},
    };
    final session = FakeSession(Role.customer);
    session.onPost = (path, body, headers) async => bookingJson(
      id: cardBookingId,
      publicCode: 'RES-0010',
      status: 'pending_payment',
      paymentMethod: 'card',
      expiresAt: '2027-01-05T00:00:00.000Z',
    );
    session.onGet = (path, params) async {
      if (path == 'me/bookings/$cardBookingId') return detail;
      throw StateError('GET no simulado: $path');
    };
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    expect(find.text('Tarjeta'), findsOneWidget);
    await tester.tap(find.byKey(_slotKey(todayDate, 15)));
    await tester.pump();
    await tester.ensureVisible(find.text('Tarjeta'));
    await tester.tap(find.text('Tarjeta'));
    await tester.pump();
    await tester.ensureVisible(find.text('Confirmar reserva'));
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(session.posts.single.body['paymentMethod'], 'card');
    expect(find.text('Reserva registrada'), findsOneWidget);
    expect(find.text('Pendiente de pago'), findsOneWidget);
    expect(find.text('Pagar reserva'), findsOneWidget);
    await tester.ensureVisible(find.text('Pagar reserva'));
    await tester.tap(find.text('Pagar reserva'));
    await tester.pumpAndSettle();
    expect(find.text('Pago con tarjeta'), findsOneWidget);
    expect(find.text('Abrir enlace de pago'), findsOneWidget);
    expect(find.text('Tiempo restante: 08:00'), findsOneWidget);
  });

  testWidgets('ofrece volver a la misma franja solo si sigue disponible', (
    tester,
  ) async {
    final api = BookingApiMock();
    final session = FakeSession(Role.customer)
      ..onPost = (path, body, headers) async => bookingJson();
    await _pumpBooking(
      tester,
      api: api,
      session: session,
      previousStartsAt: DateTime.parse(slotInstant(todayDate, 15)),
      previousEndsAt: DateTime.parse(slotInstant(todayDate, 16)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Volver a elegir esta franja'), findsOneWidget);
    await tester.tap(find.text('Volver a elegir esta franja'));
    await tester.pump();
    await tester.ensureVisible(find.text('Confirmar reserva'));
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pumpAndSettle();
    expect(session.posts.single.body['startsAt'], slotInstant(todayDate, 15));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    api.dayResponses[todayDate] = () async =>
        dayJson(todayDate, slots: [slotJson(todayDate, hour: 16)]);
    await _pumpBooking(
      tester,
      api: api,
      session: session,
      previousStartsAt: DateTime.parse(slotInstant(todayDate, 15)),
      previousEndsAt: DateTime.parse(slotInstant(todayDate, 16)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Volver a elegir esta franja'), findsNothing);
  });

  testWidgets(
    'si la última franja se ocupa, avisa y ofrece elegir otra fecha',
    (tester) async {
      final api = BookingApiMock();
      var taken = false;
      api.dayResponses[todayDate] = () async => dayJson(
        todayDate,
        slots: [slotJson(todayDate, hour: 15, available: !taken)],
      );
      final session = FakeSession(Role.customer)
        ..onPost = (path, body, headers) async {
          taken = true;
          throw const Failure(Problem.http, 409, 'SLOT_TAKEN');
        };
      await _pumpBooking(tester, api: api, session: session);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_slotKey(todayDate, 15)));
      await tester.pump();
      await tester.ensureVisible(find.text('Confirmar reserva'));
      await tester.tap(find.text('Confirmar reserva'));
      await tester.pumpAndSettle();
      expect(
        find.text('No quedan horarios disponibles para esta fecha.'),
        findsOneWidget,
      );
      expect(find.text('Elegir otra fecha'), findsOneWidget);
      expect(
        find.textContaining('Esa franja ya no está disponible'),
        findsOneWidget,
      );
      expect(api.availabilityRequests(), hasLength(2));
      expect(find.text('COP 45.000'), findsNothing);
    },
  );

  testWidgets('Elegir otra fecha conserva sede y cancha y consulta el día', (
    tester,
  ) async {
    final api = BookingApiMock();
    api.dayResponses[todayDate] = () async =>
        dayJson(todayDate, slots: [slotJson(todayDate, available: false)]);
    api.dayResponses[nextDate] = () async =>
        dayJson(nextDate, slots: [slotJson(nextDate, hour: 16)]);
    final session = FakeSession(Role.customer);
    await _pumpBooking(tester, api: api, session: session);
    await tester.pumpAndSettle();
    expect(find.text('Elegir otra fecha'), findsOneWidget);
    await tester.tap(find.text('Elegir otra fecha'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('5').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final request = api.availabilityRequests().last;
    expect(request.path, 'public/establishments/$bookingSlug/availability');
    expect(request.queryParameters, {
      'date': nextDate,
      'spaceId': bookingSpaceId,
    });
    expect(find.text(bookingVenueName), findsOneWidget);
    expect(find.text(bookingSpaceName), findsOneWidget);
    expect(find.text('11:00 – 12:00'), findsOneWidget);
  });
}
