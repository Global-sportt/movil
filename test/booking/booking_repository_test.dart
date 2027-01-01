import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/auth/session_repository.dart';
import 'package:movil/features/booking/booking_repository.dart';

import '../auth/mocks/session_mock.dart' show MemoryVault;
import 'mocks/booking_mock.dart';

Future<Booking> _create(
  BookingRepository repository, {
  BookingPaymentMethod method = BookingPaymentMethod.cash,
  String key = 'clave-1',
}) => repository.create(
  spaceId: bookingSpaceId,
  startsAt: DateTime.utc(2027, 1, 4, 15),
  endsAt: DateTime.utc(2027, 1, 4, 16),
  method: method,
  idempotencyKey: key,
);

Api _failingApi(String? code, int status) => Api(
  Dio(BaseOptions(baseUrl: 'https://example.test/api/v1/'))
    ..interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) => handler.reject(
          DioException(
            requestOptions: options,
            type: DioExceptionType.badResponse,
            response: Response<Object?>(
              requestOptions: options,
              statusCode: status,
              data: code == null
                  ? null
                  : {'status': status, 'code': code, 'message': 'Conflicto'},
            ),
          ),
        ),
      ),
    ),
);

void main() {
  group('BookingRepository', () {
    test(
      'crea la reserva con la franja exacta y la clave de idempotencia',
      () async {
        final session = FakeSession(Role.customer)
          ..onPost = (path, body, headers) async => bookingJson();
        final repository = BookingRepository(session);
        final booking = await _create(repository);
        expect(session.posts.single.path, 'bookings');
        expect(session.posts.single.headers, {'Idempotency-Key': 'clave-1'});
        expect(session.posts.single.body, {
          'spaceId': bookingSpaceId,
          'startsAt': '2027-01-04T15:00:00.000Z',
          'endsAt': '2027-01-04T16:00:00.000Z',
          'paymentMethod': 'cash',
        });
        expect(booking.id, 'booking-1');
        expect(booking.publicCode, 'RES-0001');
        expect(booking.status, 'confirmed');
        expect(booking.isConfirmed, isTrue);
        expect(booking.totalMinor, BigInt.from(45000));
        expect(booking.currency, 'COP');
        expect(booking.paymentMethod, 'cash');
        expect(booking.expiresAt, isNull);
      },
    );

    test(
      'envía transfer y conserva el estado devuelto por el servidor',
      () async {
        final session = FakeSession(Role.customer)
          ..onPost = (path, body, headers) async =>
              bookingJson(status: 'pending_payment', paymentMethod: 'transfer');
        final repository = BookingRepository(session);
        final booking = await _create(
          repository,
          method: BookingPaymentMethod.transfer,
        );
        expect(session.posts.single.body['paymentMethod'], 'transfer');
        expect(booking.isPendingPayment, isTrue);
      },
    );

    test('rechaza respuestas incompletas o con importe inválido', () async {
      final session = FakeSession(Role.customer)
        ..onPost = (path, body, headers) async =>
            bookingJson(totalMinor: '45.000');
      await expectLater(
        _create(BookingRepository(session)),
        throwsA(
          isA<Failure>().having((f) => f.kind, 'kind', Problem.invalidData),
        ),
      );
      final incomplete = bookingJson()..remove('publicCode');
      session.onPost = (path, body, headers) async => incomplete;
      await expectLater(
        _create(BookingRepository(session)),
        throwsA(
          isA<Failure>().having((f) => f.kind, 'kind', Problem.invalidData),
        ),
      );
    });

    test(
      'busca en mis reservas el intento previo con los mismos datos',
      () async {
        final session = FakeSession(Role.customer)
          ..onGet = (path, params) async => {
            'items': [
              bookingJson(
                id: 'otra',
                startsAt: '2027-01-04T17:00:00.000Z',
                endsAt: '2027-01-04T18:00:00.000Z',
              ),
              bookingJson(id: 'previa', publicCode: 'RES-0009'),
            ],
            'nextCursor': null,
            'hasMore': false,
          };
        final found = await BookingRepository(session).findAttempt(
          spaceId: bookingSpaceId,
          startsAt: DateTime.utc(2027, 1, 4, 15),
          endsAt: DateTime.utc(2027, 1, 4, 16),
          method: BookingPaymentMethod.cash,
        );
        expect(session.gets.single.path, 'me/bookings');
        expect(session.gets.single.params, {'limit': 20});
        expect(found?.id, 'previa');
      },
    );

    test('ignora canceladas o vencidas y elige la más reciente', () async {
      final session = FakeSession(Role.customer)
        ..onGet = (path, params) async => {
          'items': [
            bookingJson(id: 'cancelada', status: 'cancelled'),
            bookingJson(id: 'vencida', status: 'expired'),
            bookingJson(id: 'vieja', createdAt: '2027-01-04T09:00:00.000Z'),
            bookingJson(id: 'nueva', createdAt: '2027-01-04T11:00:00.000Z'),
          ],
          'nextCursor': null,
          'hasMore': false,
        };
      final found = await BookingRepository(session).findAttempt(
        spaceId: bookingSpaceId,
        startsAt: DateTime.utc(2027, 1, 4, 15),
        endsAt: DateTime.utc(2027, 1, 4, 16),
        method: BookingPaymentMethod.cash,
      );
      expect(found?.id, 'nueva');

      session.onGet = (path, params) async => {
        'items': [
          bookingJson(id: 'cancelada', status: 'cancelled'),
          bookingJson(id: 'vencida', status: 'expired'),
        ],
        'nextCursor': null,
        'hasMore': false,
      };
      final none = await BookingRepository(session).findAttempt(
        spaceId: bookingSpaceId,
        startsAt: DateTime.utc(2027, 1, 4, 15),
        endsAt: DateTime.utc(2027, 1, 4, 16),
        method: BookingPaymentMethod.cash,
      );
      expect(none, isNull);
    });

    test('acepta la lista legacy y omite filas incompletas', () async {
      final session = FakeSession(Role.customer)
        ..onGet = (path, params) async => [
          {'id': 'roto'},
          bookingJson(id: 'previa'),
        ];
      final found = await BookingRepository(session).findAttempt(
        spaceId: bookingSpaceId,
        startsAt: DateTime.utc(2027, 1, 4, 15),
        endsAt: DateTime.utc(2027, 1, 4, 16),
        method: BookingPaymentMethod.cash,
      );
      expect(found?.id, 'previa');
      session.onGet = (path, params) async => {
        'items': [bookingJson(paymentMethod: 'card')],
        'nextCursor': null,
        'hasMore': false,
      };
      final missing = await BookingRepository(session).findAttempt(
        spaceId: bookingSpaceId,
        startsAt: DateTime.utc(2027, 1, 4, 15),
        endsAt: DateTime.utc(2027, 1, 4, 16),
        method: BookingPaymentMethod.cash,
      );
      expect(missing, isNull);
    });

    test(
      'una página paginada sin hasMore válido no se toma como búsqueda vacía',
      () async {
        // `hasMore` ausente o que no sea booleano deja la búsqueda sin
        // confirmar: devolver `null` descartaría la clave de un intento vivo.
        for (final page in <Json>[
          {'items': <Json>[]},
          {'items': <Json>[], 'hasMore': 'false', 'nextCursor': null},
          {'items': <Json>[], 'hasMore': 0, 'nextCursor': null},
          {'items': <Json>[], 'hasMore': null, 'nextCursor': 'pagina-2'},
        ]) {
          final session = FakeSession(Role.customer)
            ..onGet = (path, params) async => page;
          await expectLater(
            BookingRepository(session).findAttempt(
              spaceId: bookingSpaceId,
              startsAt: DateTime.utc(2027, 1, 4, 15),
              endsAt: DateTime.utc(2027, 1, 4, 16),
              method: BookingPaymentMethod.cash,
            ),
            throwsA(
              isA<Failure>().having((f) => f.kind, 'kind', Problem.invalidData),
            ),
          );
          expect(session.gets, hasLength(1));
        }
      },
    );

    test(
      'recorre la paginación y encuentra la reserva en una página siguiente',
      () async {
        final session = FakeSession(Role.customer)
          ..onGet = (path, params) async {
            if (params?['cursor'] == 'pagina-2') {
              return {
                'items': [bookingJson(id: 'previa', publicCode: 'RES-0009')],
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
        final found = await BookingRepository(session).findAttempt(
          spaceId: bookingSpaceId,
          startsAt: DateTime.utc(2027, 1, 4, 15),
          endsAt: DateTime.utc(2027, 1, 4, 16),
          method: BookingPaymentMethod.cash,
        );
        expect(found?.id, 'previa');
        expect(session.gets, hasLength(2));
        expect(session.gets[0].params, {'limit': 20});
        expect(session.gets[1].params, {'limit': 20, 'cursor': 'pagina-2'});
      },
    );

    test(
      'un vacío en la última página es la única respuesta definitiva',
      () async {
        Future<Booking?> none(Json page, List<Json?> cursors) {
          final session = FakeSession(Role.customer)
            ..onGet = (path, params) async {
              cursors.add(params);
              if (params?['cursor'] == null) {
                return {
                  'items': <Json>[],
                  'nextCursor': 'pagina-2',
                  'hasMore': true,
                };
              }
              return page;
            };
          return BookingRepository(session).findAttempt(
            spaceId: bookingSpaceId,
            startsAt: DateTime.utc(2027, 1, 4, 15),
            endsAt: DateTime.utc(2027, 1, 4, 16),
            method: BookingPaymentMethod.cash,
          );
        }

        final cursors = <Json?>[];
        expect(
          await none({
            'items': <Json>[],
            'nextCursor': null,
            'hasMore': false,
          }, cursors),
          isNull,
        );
        expect(cursors, hasLength(2));
      },
    );

    test('una página que falla no da por descartado el intento', () async {
      final session = FakeSession(Role.customer)
        ..onGet = (path, params) async {
          if (params?['cursor'] == null) {
            return {
              'items': <Json>[],
              'nextCursor': 'pagina-2',
              'hasMore': true,
            };
          }
          throw const Failure(Problem.connection);
        };
      await expectLater(
        BookingRepository(session).findAttempt(
          spaceId: bookingSpaceId,
          startsAt: DateTime.utc(2027, 1, 4, 15),
          endsAt: DateTime.utc(2027, 1, 4, 16),
          method: BookingPaymentMethod.cash,
        ),
        throwsA(
          isA<Failure>().having((f) => f.kind, 'kind', Problem.connection),
        ),
      );
    });

    test(
      'una paginación que no avanza no se toma como búsqueda vacía',
      () async {
        final session = FakeSession(Role.customer)
          ..onGet = (path, params) async => {
            'items': <Json>[],
            'nextCursor': 'mismo-cursor',
            'hasMore': true,
          };
        await expectLater(
          BookingRepository(session).findAttempt(
            spaceId: bookingSpaceId,
            startsAt: DateTime.utc(2027, 1, 4, 15),
            endsAt: DateTime.utc(2027, 1, 4, 16),
            method: BookingPaymentMethod.cash,
          ),
          throwsA(
            isA<Failure>().having((f) => f.kind, 'kind', Problem.invalidData),
          ),
        );
        expect(session.gets, hasLength(2));
      },
    );
  });

  group('Idempotency-Key', () {
    test('genera un UUID v4 distinto por intento', () {
      final keys = {for (var i = 0; i < 20; i++) newIdempotencyKey()};
      expect(keys, hasLength(20));
      final pattern = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );
      expect(keys.every(pattern.hasMatch), isTrue);
    });
  });

  group('API y sesión', () {
    test('expone el código de negocio y envía encabezados propios', () async {
      final captured = <RequestOptions>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1/'))
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              captured.add(options);
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.badResponse,
                  response: Response<Object?>(
                    requestOptions: options,
                    statusCode: 409,
                    data: {
                      'status': 409,
                      'code': 'SLOT_TAKEN',
                      'message': 'La franja ya no está disponible.',
                    },
                  ),
                ),
              );
            },
          ),
        );
      await expectLater(
        Api(dio).post<Json>(
          'bookings',
          {'spaceId': bookingSpaceId},
          token: 'access-1',
          headers: {'Idempotency-Key': 'clave-1'},
        ),
        throwsA(
          isA<Failure>()
              .having((f) => f.status, 'status', 409)
              .having((f) => f.code, 'code', 'SLOT_TAKEN'),
        ),
      );
      expect(captured.single.headers['Authorization'], 'Bearer access-1');
      expect(captured.single.headers['Idempotency-Key'], 'clave-1');
    });

    test('un error sin cuerpo de negocio conserva el estado', () async {
      await expectLater(
        _failingApi(null, 500).post<Json>('bookings', const {}),
        throwsA(
          isA<Failure>()
              .having((f) => f.status, 'status', 500)
              .having((f) => f.code, 'code', isNull),
        ),
      );
    });

    test('traduce los códigos de conflicto a mensajes accionables', () {
      expect(
        bookingErrorMessage(const Failure(Problem.http, 409, 'SLOT_TAKEN')),
        'Esa franja ya no está disponible. Elige otro horario.',
      );
      expect(
        bookingErrorMessage(
          const Failure(Problem.http, 409, 'IDEMPOTENCY_KEY_REUSED'),
        ),
        contains('Ya registramos un intento con estos datos'),
      );
      expect(
        bookingErrorMessage(
          const Failure(Problem.http, 404, 'SPACE_NOT_FOUND'),
        ),
        'La cancha ya no está disponible.',
      );
      expect(
        bookingErrorMessage(const Failure(Problem.http, 409)),
        'La reserva no se pudo completar por un conflicto de horario.',
      );
      expect(
        bookingErrorMessage(const Failure(Problem.connection)),
        const Failure(Problem.connection).message,
      );
    });

    test('la sesión adjunta el token y la clave al crear la reserva', () async {
      final requests = <RequestOptions>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1/'))
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              requests.add(options);
              final data = switch (options.path) {
                'auth/login' => {
                  'user': {
                    'id': 'user-1',
                    'displayName': 'Alex',
                    'status': 'active',
                  },
                  'accessToken': 'access-1',
                  'refreshToken': 'refresh-1',
                  'accessTokenExpiresAt': DateTime.now()
                      .toUtc()
                      .add(const Duration(minutes: 15))
                      .toIso8601String(),
                },
                'me/establishments' => [
                  {'groups': <String>[], 'status': 'active'},
                ],
                'bookings' => bookingJson(),
                _ => throw StateError('Ruta no simulada: ${options.path}'),
              };
              handler.resolve(
                Response<Object?>(
                  requestOptions: options,
                  data: data,
                  statusCode: 200,
                ),
              );
            },
          ),
        );
      final repository = SessionRepository(Api(dio), MemoryVault());
      final session = await repository.login('cliente@example.test', 'clave');
      expect(session.role, Role.customer);
      final created = await repository.authedPost<Json>(
        'bookings',
        {'spaceId': bookingSpaceId},
        headers: {'Idempotency-Key': 'clave-9'},
      );
      expect(Booking.fromJson(created).id, 'booking-1');
      expect(requests.last.headers['Authorization'], 'Bearer access-1');
      expect(requests.last.headers['Idempotency-Key'], 'clave-9');
    });

    test('sin sesión las llamadas autenticadas responden 401', () async {
      final repository = SessionRepository(Api(Dio()), MemoryVault());
      await expectLater(
        repository.authedGet<Json>('me/bookings'),
        throwsA(isA<Failure>().having((f) => f.status, 'status', 401)),
      );
      await expectLater(
        repository.authedPost<Json>('bookings', const {}),
        throwsA(isA<Failure>().having((f) => f.status, 'status', 401)),
      );
    });
  });

  group('pago de reserva propia', () {
    test('crea con tarjeta y conserva el vencimiento devuelto', () async {
      final session = FakeSession(Role.customer)
        ..onPost = (path, body, headers) async => bookingJson(
          status: 'pending_payment',
          paymentMethod: 'card',
          expiresAt: '2027-01-04T12:08:00.000Z',
        );
      final booking = await _create(
        BookingRepository(session),
        method: BookingPaymentMethod.card,
      );
      expect(session.posts.single.body['paymentMethod'], 'card');
      expect(booking.isPendingPayment, isTrue);
      expect(booking.expiresAt, DateTime.utc(2027, 1, 4, 12, 8));
    });

    test('consulta la llave de transferencia de la reserva propia', () async {
      final session = FakeSession(Role.customer)
        ..onGet = (path, params) async => {
          'bookingId': 'booking-uuid-1',
          'publicCode': 'RES-0001',
          'paymentMethod': 'transfer',
          'status': 'confirmed',
          'totalMinor': '45000',
          'currency': 'COP',
          'expiresAt': null,
          'transferKey': 'llave-fria-1234',
        };
      final instructions = await BookingRepository(session)
          .transferInstructions('booking-uuid-1');
      expect(
        session.gets.single.path,
        'me/bookings/booking-uuid-1/transfer-instructions',
      );
      expect(instructions.transferKey, 'llave-fria-1234');
      expect(instructions.totalMinor, BigInt.from(45000));
      expect(instructions.status, 'confirmed');
    });

    test('rechaza instrucciones incompletas o reserva vacía', () async {
      final session = FakeSession(Role.customer)
        ..onGet = (path, params) async => {
          'bookingId': 'booking-uuid-1',
          'publicCode': 'RES-0001',
          'paymentMethod': 'transfer',
          'status': 'confirmed',
          'totalMinor': '45000',
          'currency': 'COP',
          'expiresAt': null,
        };
      await expectLater(
        BookingRepository(session).transferInstructions('booking-uuid-1'),
        throwsA(
          isA<Failure>().having((f) => f.kind, 'kind', Problem.invalidData),
        ),
      );
      final requests = session.gets.length;
      session.onGet = (path, params) async => {
        'bookingId': 'booking-uuid-1',
        'publicCode': 'RES-0001',
        'paymentMethod': 'transfer',
        'status': 'confirmed',
        'totalMinor': '45000',
        'currency': 'COP',
        'expiresAt': null,
        'transferKey': 'llave-fria-1234',
      };
      await expectLater(
        BookingRepository(session).transferInstructions('  '),
        throwsA(
          isA<Failure>().having((f) => f.kind, 'kind', Problem.invalidData),
        ),
      );
      expect(session.gets, hasLength(requests));
    });
  });
}
