import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movil/app/app.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/auth/session_repository.dart';
import 'package:movil/features/discovery/courts_section.dart';
import 'package:movil/features/discovery/venue_banner.dart';

import '../auth/mocks/session_mock.dart' show MemoryVault, oldRefresh, testing;
import 'mocks/booking_mock.dart';

class _RouterBackend {
  int refreshes = 0;
  int bookingPosts = 0;
  Completer<void>? holdRefresh;
  final requests = <RequestOptions>[];

  late final api = Api(
    Dio(BaseOptions(baseUrl: 'https://example.test/api/v1/'))
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            requests.add(options);
            switch (options.path) {
              case 'auth/refresh':
                refreshes++;
                final access = 'access-$refreshes';
                final hold = holdRefresh;
                if (hold != null) await hold.future;
                _reply(handler, options, 200, _session(access));
              case 'me/establishments':
                _reply(handler, options, 200, [
                  {'groups': <String>[], 'status': 'active'},
                ]);
              case 'auth/residence-cities':
                _reply(handler, options, 200, [
                  {'name': 'Cali', 'department': 'Valle del Cauca'},
                ]);
              case 'public/establishments':
                _reply(handler, options, 200, {
                  'items': [
                    {
                      'name': bookingVenueName,
                      'slug': bookingSlug,
                      'distanceKm': 2.5,
                    },
                  ],
                });
              case 'public/establishments/sede-prueba':
                _reply(handler, options, 200, {
                  'name': bookingVenueName,
                  'city': 'Cali',
                });
              case 'bookings':
                bookingPosts++;
                if (bookingPosts == 1) {
                  _reply(handler, options, 401, {
                    'status': 401,
                    'code': 'UNAUTHORIZED',
                  });
                  return;
                }
                _reply(
                  handler,
                  options,
                  201,
                  bookingJson(id: 'booking-r', publicCode: 'RES-7777'),
                );
              default:
                if (options.path.endsWith('/availability')) {
                  final date =
                      options.queryParameters['date'] as String? ?? todayDate;
                  _reply(handler, options, 200, dayJson(date));
                  return;
                }
                throw StateError('Ruta no simulada: ${options.path}');
            }
          },
        ),
      ),
  );

  Json _session(String access) => {
    'user': {'id': 'user-1', 'displayName': 'Alex', 'status': 'active'},
    'accessToken': access,
    'refreshToken': 'refresh-renovado',
    'accessTokenExpiresAt': DateTime.now()
        .toUtc()
        .add(const Duration(minutes: 15))
        .toIso8601String(),
  };

  void _reply(
    RequestInterceptorHandler handler,
    RequestOptions options,
    int status,
    Object? data,
  ) {
    final response = Response<Object?>(
      requestOptions: options,
      data: data,
      statusCode: status,
    );
    if (status >= 200 && status < 300) {
      handler.resolve(response);
    } else {
      handler.reject(
        DioException(
          requestOptions: options,
          type: DioExceptionType.badResponse,
          response: response,
        ),
      );
    }
  }

  List<RequestOptions> posts(String path) => [
    for (final request in requests)
      if (request.path == path) request,
  ];
}

void main() {
  testWidgets('un 401 al reservar renueva la sesión sin cerrar la reserva', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final backend = _RouterBackend();
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          apiProvider.overrideWithValue(backend.api),
          configProvider.overrideWithValue(testing),
          vaultProvider.overrideWithValue(MemoryVault()..value = oldRefresh),
          calendarClockProvider.overrideWithValue(() => fixedNow),
        ],
        child: const GlobalSport(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elegir ciudad manualmente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buscar ciudad'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cali').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(VenueBanner));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reservar'));
    await tester.pumpAndSettle();
    expect(find.text('Nueva reserva'), findsOneWidget);
    await tester.tap(
      find.byKey(ValueKey('booking-slot-${slotInstant(todayDate, 15)}')),
    );
    await tester.pump();
    final hold = Completer<void>();
    backend.holdRefresh = hold;
    await tester.tap(find.text('Confirmar reserva'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    // La renovación sigue en curso: la pantalla de reserva no se cierra.
    expect(find.text('Nueva reserva'), findsOneWidget);
    expect(find.text('Reservando…'), findsOneWidget);
    hold.complete();
    await tester.pumpAndSettle();
    expect(find.text('Reserva confirmada'), findsOneWidget);
    expect(find.text('RES-7777'), findsOneWidget);
    final posts = backend.posts('bookings');
    expect(posts, hasLength(2));
    expect(posts.first.headers['Idempotency-Key'], isNotNull);
    expect(
      posts.last.headers['Idempotency-Key'],
      posts.first.headers['Idempotency-Key'],
    );
    expect(posts.last.headers['Authorization'], 'Bearer access-2');
    expect(backend.refreshes, 2);
  });
}
