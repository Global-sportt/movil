import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/auth/session_repository.dart';
import 'package:movil/features/auth/session_view_model.dart';
import 'package:movil/features/booking/booking_page.dart';
import 'package:movil/features/booking/booking_payment.dart';
import 'package:movil/features/booking/booking_payment_page.dart';
import 'package:movil/features/booking/booking_repository.dart';
import 'package:movil/features/bookings/my_bookings_repository.dart';
import 'package:movil/features/discovery/courts_section.dart';

import '../auth/mocks/session_mock.dart' show testing;
import 'mocks/booking_mock.dart';

const paymentBookingId = '11111111-1111-4111-8111-111111111111';
const paymentDetailPath = 'me/bookings/$paymentBookingId';
const paymentInstructionsPath =
    'me/bookings/$paymentBookingId/transfer-instructions';
final paymentNow = DateTime.utc(2027, 1, 4, 12);

Json paymentBookingJson({
  String id = paymentBookingId,
  String publicCode = 'RES-2001',
  String status = 'pending_payment',
  String paymentMethod = 'card',
  String? expiresAt = '2027-01-04T12:08:00.000Z',
  String? paymentStatus,
  String? spaceSlug,
  String? establishmentSlug = 'sede-norte',
  String? timezone = 'America/Bogota',
}) => {
  'id': id,
  'publicCode': publicCode,
  'establishmentId': 'est-1',
  'spaceId': 'space-1',
  'playerId': 'user-1',
  'createdByUserId': 'user-1',
  'status': status,
  'paymentMethod': paymentMethod,
  'totalMinor': '45000',
  'currency': 'COP',
  'startsAt': '2027-01-05T15:00:00.000Z',
  'endsAt': '2027-01-05T16:00:00.000Z',
  'expiresAt': expiresAt,
  'createdAt': '2027-01-04T10:00:00.000Z',
  'updatedAt': '2027-01-04T10:00:00.000Z',
  'establishment': {
    'id': 'est-1',
    'name': 'Sede Norte',
    'timezone': ?timezone,
    'slug': ?establishmentSlug,
  },
  'space': {'id': 'space-1', 'name': 'Cancha Norte', 'slug': ?spaceSlug},
  'paymentStatus': ?paymentStatus,
};

Json transferInstructionsJson({
  String transferKey = 'llave-fria-1234',
  String status = 'confirmed',
}) => {
  'bookingId': paymentBookingId,
  'publicCode': 'RES-2001',
  'paymentMethod': 'transfer',
  'status': status,
  'totalMinor': '45000',
  'currency': 'COP',
  'expiresAt': null,
  'transferKey': transferKey,
};

class PaymentBackend {
  PaymentBackend(this.detail);

  Json detail;
  final detailQueue = <Json>[];
  Json? instructions;
  Object? detailError;
  Object? instructionsError;
  final paths = <String>[];

  Future<Object?> onGet(String path, Json? params) async {
    paths.add(path);
    if (path == paymentDetailPath) {
      if (detailError != null) {
        final error = detailError!;
        detailError = null;
        throw error;
      }
      if (detailQueue.isNotEmpty) return detailQueue.removeAt(0);
      return detail;
    }
    if (path == paymentInstructionsPath) {
      if (instructionsError != null) throw instructionsError!;
      return instructions!;
    }
    throw StateError('GET no simulado: $path');
  }
}

FakeSession _session(PaymentBackend backend) =>
    FakeSession(Role.customer)..onGet = backend.onGet;

Future<void> _pumpPayment(
  WidgetTester tester, {
  required FakeSession session,
  List<Duration> pollDelays = const [Duration.zero],
  ExternalLinkLauncher? launcher,
  ClipboardCopier? copier,
  BookingRebookTarget? rebookTarget,
  DateTime Function()? clock,
  Api? api,
  AppConfig? config,
  MyBooking? initial,
  String? bookingId = paymentBookingId,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sessionProvider.overrideWith(() => session),
        configProvider.overrideWithValue(config ?? testing),
        calendarClockProvider.overrideWithValue(clock ?? () => paymentNow),
        externalLinkLauncherProvider.overrideWithValue(
          launcher ?? (_) async => true,
        ),
        clipboardCopierProvider.overrideWithValue(copier ?? (_) async {}),
        bookingPaymentPollDelaysProvider.overrideWithValue(pollDelays),
        if (api != null) apiProvider.overrideWithValue(api),
      ],
      child: MaterialApp(
        home: BookingPaymentPage(
          bookingId: bookingId ?? paymentBookingId,
          timezone: bookingTimezone,
          rebookTarget: rebookTarget,
          initial: initial,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  Future<void> tapVisible(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'tarjeta pendiente muestra resumen, cuenta regresiva y abre el portal',
    (tester) async {
      final backend = PaymentBackend(paymentBookingJson());
      final launched = <Uri>[];
      await _pumpPayment(
        tester,
        session: _session(backend),
        launcher: (uri) async {
          launched.add(uri);
          return true;
        },
      );
      expect(find.text('Pago de la reserva'), findsOneWidget);
      expect(find.text('RES-2001'), findsOneWidget);
      expect(find.text('Sede Norte'), findsOneWidget);
      expect(find.text('Cancha Norte'), findsOneWidget);
      expect(find.text('10:00 – 11:00'), findsOneWidget);
      expect(find.text('COP 45.000'), findsOneWidget);
      expect(find.text('Pendiente de pago'), findsOneWidget);
      expect(find.text('Tiempo restante: 08:00'), findsOneWidget);
      expect(find.text('Pago en curso'), findsOneWidget);

      await tapVisible(tester, 'Abrir enlace de pago');
      expect(
        launched.single.toString(),
        'https://app.example.test/pagar/reserva/$paymentBookingId',
      );
      expect(launched.single.userInfo, isEmpty);
      expect(launched.single.hasQuery, isFalse);
      expect(launched.single.hasFragment, isFalse);
      expect(
        backend.paths.where((path) => path == paymentDetailPath),
        hasLength(2),
      );

      backend.detail = paymentBookingJson(
        status: 'confirmed',
        paymentStatus: 'paid',
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(
        find.text('El pago de la reserva fue confirmado.'),
        findsOneWidget,
      );
      expect(find.text('Confirmada'), findsOneWidget);
      expect(find.text('Pagado'), findsOneWidget);
      expect(find.text('Abrir enlace de pago'), findsNothing);
    },
  );

  testWidgets('la cuenta regresiva deshabilita el pago al vencer', (
    tester,
  ) async {
    var clock = paymentNow;
    final backend = PaymentBackend(
      paymentBookingJson(expiresAt: '2027-01-04T12:00:05.000Z'),
    );
    await _pumpPayment(tester, session: _session(backend), clock: () => clock);
    expect(find.text('Tiempo restante: 00:05'), findsOneWidget);
    clock = paymentNow.add(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('El plazo para pagar venció.'), findsOneWidget);
    expect(find.text('Abrir enlace de pago'), findsNothing);
    expect(find.text('Elegir horario'), findsOneWidget);
  });

  testWidgets('reserva vencida permite volver a elegir la misma franja', (
    tester,
  ) async {
    final backend = PaymentBackend(
      paymentBookingJson(expiresAt: '2027-01-04T11:59:00.000Z'),
    );
    final bookingApi = BookingApiMock();
    final launched = <Uri>[];
    await _pumpPayment(
      tester,
      session: _session(backend),
      api: bookingApi.api,
      launcher: (uri) async {
        launched.add(uri);
        return true;
      },
      rebookTarget: const BookingRebookTarget(
        slug: bookingSlug,
        spaceId: bookingSpaceId,
        spaceName: bookingSpaceName,
        venueName: bookingVenueName,
        timezone: bookingTimezone,
        paymentMethod: BookingPaymentMethod.card,
      ),
    );
    expect(find.text('El plazo para pagar venció.'), findsOneWidget);
    expect(find.text('Abrir enlace de pago'), findsNothing);
    expect(launched, isEmpty);
    await tapVisible(tester, 'Elegir horario');
    final page = tester.widget<BookingPage>(find.byType(BookingPage));
    expect(page.slug, bookingSlug);
    expect(page.spaceId, bookingSpaceId);
    expect(page.initialMethod, BookingPaymentMethod.card);
    expect(page.previousStartsAt, DateTime.utc(2027, 1, 5, 15));
    expect(page.previousEndsAt, DateTime.utc(2027, 1, 5, 16));
    expect(find.text('Volver a elegir esta franja'), findsOneWidget);
  });

  testWidgets(
    'antes de abrir el enlace comprueba que el bloqueo siga vigente',
    (tester) async {
      final backend = PaymentBackend(paymentBookingJson());
      backend.detailQueue.addAll([
        paymentBookingJson(),
        paymentBookingJson(
          status: 'expired',
          paymentStatus: 'pending',
          expiresAt: '2027-01-04T11:59:00.000Z',
        ),
      ]);
      final launched = <Uri>[];
      await _pumpPayment(
        tester,
        session: _session(backend),
        launcher: (uri) async {
          launched.add(uri);
          return true;
        },
      );
      await tapVisible(tester, 'Abrir enlace de pago');
      expect(launched, isEmpty);
      expect(find.text('Abrir enlace de pago'), findsNothing);
      expect(find.text('Elegir horario'), findsOneWidget);
    },
  );

  testWidgets('transferencia muestra la llave y la copia al portapapeles', (
    tester,
  ) async {
    final backend = PaymentBackend(
      paymentBookingJson(paymentMethod: 'transfer', status: 'confirmed'),
    )..instructions = transferInstructionsJson();
    final copied = <String>[];
    await _pumpPayment(
      tester,
      session: _session(backend),
      copier: (text) async => copied.add(text),
    );
    expect(find.text('Pago por transferencia'), findsOneWidget);
    expect(find.text('Llave de transferencia'), findsOneWidget);
    expect(find.text('llave-fria-1234'), findsOneWidget);
    expect(find.text('Abrir enlace de pago'), findsNothing);
    expect(backend.paths, contains(paymentInstructionsPath));
    await tapVisible(tester, 'Copiar llave');
    expect(copied, ['llave-fria-1234']);
    expect(find.text('Llave copiada.'), findsOneWidget);
    expect(
      find.textContaining('Esto no es un comprobante de pago'),
      findsOneWidget,
    );
  });

  testWidgets('transferencia sin llave disponible muestra error y reintenta', (
    tester,
  ) async {
    final backend = PaymentBackend(
      paymentBookingJson(paymentMethod: 'transfer', status: 'confirmed'),
    )..instructions = transferInstructionsJson(transferKey: 'llave-nueva-9');
    backend.instructionsError = const Failure(
      Problem.http,
      409,
      'TRANSFER_KEY_NOT_AVAILABLE',
    );
    await _pumpPayment(tester, session: _session(backend));
    expect(
      find.text(
        'La llave de transferencia no está disponible para esta reserva.',
      ),
      findsOneWidget,
    );
    expect(find.text('llave-nueva-9'), findsNothing);
    backend.instructionsError = null;
    await tapVisible(tester, 'Reintentar');
    expect(find.text('llave-nueva-9'), findsOneWidget);
  });

  testWidgets('efectivo muestra valor e indicaciones sin enlace ni llave', (
    tester,
  ) async {
    final backend = PaymentBackend(
      paymentBookingJson(
        paymentMethod: 'cash',
        status: 'confirmed',
        expiresAt: null,
        paymentStatus: 'not_required',
      ),
    );
    await _pumpPayment(tester, session: _session(backend));
    expect(find.text('Pago en efectivo'), findsOneWidget);
    expect(find.text('Valor a pagar: COP 45.000'), findsOneWidget);
    expect(find.text('Confirmada'), findsOneWidget);
    expect(find.text('No requiere pago'), findsOneWidget);
    expect(find.text('Abrir enlace de pago'), findsNothing);
    expect(find.text('Copiar llave'), findsNothing);
    expect(backend.paths, isNot(contains(paymentInstructionsPath)));
  });

  testWidgets('error al consultar la reserva permite reintentar', (
    tester,
  ) async {
    final backend = PaymentBackend(paymentBookingJson())
      ..detailError = const Failure(Problem.connection);
    await _pumpPayment(tester, session: _session(backend));
    expect(
      find.text('No hay conexión con el servidor. Revisa tu red.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Pago de la reserva'), findsOneWidget);
    expect(find.text('Abrir enlace de pago'), findsOneWidget);
  });

  testWidgets('un fallo al abrir el portal muestra aviso', (tester) async {
    final backend = PaymentBackend(paymentBookingJson());
    await _pumpPayment(
      tester,
      session: _session(backend),
      launcher: (_) async => false,
    );
    await tapVisible(tester, 'Abrir enlace de pago');
    expect(
      find.text('No pudimos abrir el enlace de pago. Intenta de nuevo.'),
      findsOneWidget,
    );
  });

  testWidgets('un id inválido no consulta la API', (tester) async {
    final backend = PaymentBackend(paymentBookingJson());
    await _pumpPayment(
      tester,
      session: _session(backend),
      bookingId: 'no-es-uuid',
    );
    expect(find.text('La reserva no es válida.'), findsOneWidget);
    expect(backend.paths, isEmpty);
  });

  testWidgets('tarjeta sin vencimiento permite abrir el enlace sin contador', (
    tester,
  ) async {
    final backend = PaymentBackend(paymentBookingJson(expiresAt: null));
    final launched = <Uri>[];
    await _pumpPayment(
      tester,
      session: _session(backend),
      launcher: (uri) async {
        launched.add(uri);
        return true;
      },
    );
    expect(
      find.text('Completa el pago mientras la reserva siga pendiente.'),
      findsOneWidget,
    );
    expect(find.textContaining('Tiempo restante'), findsNothing);
    await tapVisible(tester, 'Abrir enlace de pago');
    expect(launched, hasLength(1));
  });

  testWidgets(
    'reserva cancelada deshabilita el enlace y pide volver a la sede',
    (tester) async {
      final backend = PaymentBackend(
        paymentBookingJson(status: 'cancelled', paymentStatus: 'pending'),
      );
      await _pumpPayment(tester, session: _session(backend));
      expect(
        find.text(
          'La reserva fue cancelada; el enlace de pago ya no está disponible.',
        ),
        findsOneWidget,
      );
      expect(find.text('Abrir enlace de pago'), findsNothing);
      await tapVisible(tester, 'Elegir horario');
      expect(
        find.text('Vuelve a la ficha de la sede para elegir otro horario.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('actualizar estado consulta la API y refleja la confirmación', (
    tester,
  ) async {
    final backend = PaymentBackend(paymentBookingJson());
    await _pumpPayment(tester, session: _session(backend));
    backend.detail = paymentBookingJson(
      status: 'confirmed',
      paymentStatus: 'paid',
    );
    await tapVisible(tester, 'Actualizar estado');
    expect(find.text('El pago de la reserva fue confirmado.'), findsOneWidget);
    expect(find.text('Confirmada'), findsOneWidget);
    expect(find.text('Pagado'), findsOneWidget);
  });

  testWidgets('sin WEB_APP_URL no abre el enlace y lo avisa', (tester) async {
    final backend = PaymentBackend(paymentBookingJson());
    final launched = <Uri>[];
    await _pumpPayment(
      tester,
      session: _session(backend),
      config: AppConfig(
        Environment.testing,
        'https://api.example.test/api/v1/',
      ),
      launcher: (uri) async {
        launched.add(uri);
        return true;
      },
    );
    await tapVisible(tester, 'Abrir enlace de pago');
    expect(launched, isEmpty);
    expect(find.text('No pudimos abrir el enlace de pago.'), findsOneWidget);
  });

  testWidgets('si falla la comprobación previa no abre el enlace', (
    tester,
  ) async {
    final backend = PaymentBackend(paymentBookingJson());
    final launched = <Uri>[];
    await _pumpPayment(
      tester,
      session: _session(backend),
      launcher: (uri) async {
        launched.add(uri);
        return true;
      },
    );
    backend.detailError = const Failure(Problem.connection);
    await tapVisible(tester, 'Abrir enlace de pago');
    expect(launched, isEmpty);
    expect(
      find.text('No hay conexión con el servidor. Revisa tu red.'),
      findsOneWidget,
    );
  });

  testWidgets('una excepción al abrir el portal muestra aviso', (tester) async {
    final backend = PaymentBackend(paymentBookingJson());
    await _pumpPayment(
      tester,
      session: _session(backend),
      launcher: (_) async => throw Exception('sin navegador'),
    );
    await tapVisible(tester, 'Abrir enlace de pago');
    expect(
      find.text('No pudimos abrir el enlace de pago. Intenta de nuevo.'),
      findsOneWidget,
    );
  });

  testWidgets('un fallo al copiar la llave muestra aviso', (tester) async {
    final backend = PaymentBackend(
      paymentBookingJson(paymentMethod: 'transfer', status: 'confirmed'),
    )..instructions = transferInstructionsJson();
    await _pumpPayment(
      tester,
      session: _session(backend),
      copier: (_) async => throw Exception('portapapeles'),
    );
    await tapVisible(tester, 'Copiar llave');
    expect(
      find.text('No pudimos copiar la llave. Inténtalo de nuevo.'),
      findsOneWidget,
    );
    expect(find.text('Llave copiada.'), findsNothing);
  });

  testWidgets('transferencia inactiva no consulta la llave', (tester) async {
    final backend = PaymentBackend(
      paymentBookingJson(paymentMethod: 'transfer', status: 'cancelled'),
    );
    await _pumpPayment(tester, session: _session(backend));
    expect(find.text('Pago por transferencia'), findsOneWidget);
    expect(find.text('La reserva ya no está activa.'), findsOneWidget);
    expect(backend.paths, isNot(contains(paymentInstructionsPath)));
  });

  testWidgets('efectivo pagado no vuelve a pedir el pago', (tester) async {
    final backend = PaymentBackend(
      paymentBookingJson(
        paymentMethod: 'cash',
        status: 'checked_in',
        expiresAt: null,
        paymentStatus: 'paid',
      ),
    );
    await _pumpPayment(tester, session: _session(backend));
    expect(find.text('Pago en efectivo'), findsOneWidget);
    expect(
      find.text('El pago de la reserva ya está registrado.'),
      findsOneWidget,
    );
    expect(find.textContaining('Valor a pagar'), findsNothing);
    expect(find.text('En cancha'), findsOneWidget);
    expect(find.text('Pagado'), findsOneWidget);
  });

  testWidgets('transferencia pagada no solicita otra transferencia', (
    tester,
  ) async {
    final backend = PaymentBackend(
      paymentBookingJson(
        paymentMethod: 'transfer',
        status: 'confirmed',
        paymentStatus: 'paid',
      ),
    );
    await _pumpPayment(tester, session: _session(backend));
    expect(find.text('Pago por transferencia'), findsOneWidget);
    expect(
      find.text('El pago de la reserva ya está registrado.'),
      findsOneWidget,
    );
    expect(find.text('Copiar llave'), findsNothing);
    expect(backend.paths, isNot(contains(paymentInstructionsPath)));
  });

  testWidgets('efectivo inactivo no muestra instrucciones de pago', (
    tester,
  ) async {
    final backend = PaymentBackend(
      paymentBookingJson(
        paymentMethod: 'cash',
        status: 'cancelled',
        expiresAt: null,
        paymentStatus: 'pending',
      ),
    );
    await _pumpPayment(tester, session: _session(backend));
    expect(find.text('Pago en efectivo'), findsOneWidget);
    expect(find.text('La reserva ya no está activa.'), findsOneWidget);
    expect(find.textContaining('Valor a pagar'), findsNothing);
    expect(
      find.textContaining('Paga directamente en el establecimiento'),
      findsNothing,
    );
  });

  testWidgets('tras vencer localmente se puede actualizar el estado', (
    tester,
  ) async {
    final backend = PaymentBackend(
      paymentBookingJson(expiresAt: '2027-01-04T11:59:00.000Z'),
    );
    await _pumpPayment(tester, session: _session(backend));
    expect(find.text('El plazo para pagar venció.'), findsOneWidget);
    backend.detail = paymentBookingJson(
      status: 'confirmed',
      paymentStatus: 'paid',
      expiresAt: null,
    );
    await tapVisible(tester, 'Actualizar estado');
    expect(find.text('El pago de la reserva fue confirmado.'), findsOneWidget);
    expect(find.text('El plazo para pagar venció.'), findsNothing);
  });

  testWidgets('una respuesta tardía de otra sesión no reemplaza la actual', (
    tester,
  ) async {
    final backend = PaymentBackend(paymentBookingJson());
    final session = _session(backend);
    await _pumpPayment(tester, session: session);
    final original = session.onGet!;
    final hold = Completer<void>();
    var holdNext = true;
    session.onGet = (path, params) async {
      final response = await original(path, params);
      if (holdNext && path == paymentDetailPath) {
        await hold.future;
      }
      return response;
    };
    backend.detail = paymentBookingJson(
      publicCode: 'RES-SESION-A',
      status: 'confirmed',
      paymentStatus: 'paid',
    );
    await tester.ensureVisible(find.text('Actualizar estado'));
    await tester.tap(find.text('Actualizar estado'));
    await tester.pump();
    holdNext = false;
    session.switchUser('user-2');
    backend.detail = paymentBookingJson(publicCode: 'RES-SESION-B');
    hold.complete();
    await tester.pumpAndSettle();
    expect(find.text('RES-SESION-B'), findsOneWidget);
    expect(find.text('RES-SESION-A'), findsNothing);
    expect(find.text('Abrir enlace de pago'), findsOneWidget);
  });

  testWidgets('con reserva inicial un error de recarga se avisa y reintenta', (
    tester,
  ) async {
    final initial = MyBooking.fromJson(paymentBookingJson());
    final backend = PaymentBackend(paymentBookingJson())
      ..detailError = const Failure(Problem.connection);
    await _pumpPayment(tester, session: _session(backend), initial: initial);
    expect(find.text('RES-2001'), findsOneWidget);
    expect(
      find.text('No hay conexión con el servidor. Revisa tu red.'),
      findsOneWidget,
    );
    await tapVisible(tester, 'Reintentar');
    expect(
      find.text('No hay conexión con el servidor. Revisa tu red.'),
      findsNothing,
    );
    expect(find.text('Abrir enlace de pago'), findsOneWidget);
  });

  testWidgets('una zona horaria desconocida no rompe la vista', (tester) async {
    final backend = PaymentBackend(
      paymentBookingJson(timezone: 'Zona/Inexistente'),
    );
    await _pumpPayment(tester, session: _session(backend));
    expect(find.text('RES-2001'), findsOneWidget);
    expect(find.text('Abrir enlace de pago'), findsOneWidget);
  });

  testWidgets('un fallo durante el sondeo al reanudar muestra aviso', (
    tester,
  ) async {
    final backend = PaymentBackend(paymentBookingJson());
    await _pumpPayment(
      tester,
      session: _session(backend),
      pollDelays: const [Duration(milliseconds: 1)],
    );
    backend.detailError = const Failure(Problem.connection);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 5));
    await tester.pumpAndSettle();
    expect(
      find.text('No hay conexión con el servidor. Revisa tu red.'),
      findsOneWidget,
    );
  });

  testWidgets('un reintento del detalle actualiza la reserva mostrada', (
    tester,
  ) async {
    final backend = PaymentBackend(paymentBookingJson());
    await _pumpPayment(tester, session: _session(backend));
    await tapVisible(tester, 'Actualizar estado');
    backend.detailError = const Failure(Problem.connection);
    ProviderScope.containerOf(tester.element(find.byType(BookingPaymentPage)))
        .invalidate(myBookingDetailProvider(paymentBookingId));
    await tester.pumpAndSettle();
    expect(
      find.text('No hay conexión con el servidor. Revisa tu red.'),
      findsOneWidget,
    );
    backend.detailError = null;
    backend.detail = paymentBookingJson(
      status: 'confirmed',
      paymentStatus: 'paid',
    );
    await tapVisible(tester, 'Reintentar');
    expect(find.text('El pago de la reserva fue confirmado.'), findsOneWidget);
    expect(find.text('Abrir enlace de pago'), findsNothing);
  });

  testWidgets('al cambiar de sesión se descartan las instrucciones previas', (
    tester,
  ) async {
    final backend = PaymentBackend(
      paymentBookingJson(paymentMethod: 'transfer', status: 'confirmed'),
    )..instructions = transferInstructionsJson(transferKey: 'llave-usuario-1');
    final session = _session(backend);
    await _pumpPayment(tester, session: session);
    expect(find.text('llave-usuario-1'), findsOneWidget);
    backend.instructions = transferInstructionsJson(
      transferKey: 'llave-usuario-2',
    );
    session.switchUser('user-2');
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('llave-usuario-1'), findsNothing);
    expect(find.text('llave-usuario-2'), findsOneWidget);
  });
}
