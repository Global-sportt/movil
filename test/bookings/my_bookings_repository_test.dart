import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/auth/session_repository.dart';
import 'package:movil/features/auth/session_view_model.dart';
import 'package:movil/features/bookings/my_bookings_repository.dart';

import '../auth/mocks/session_mock.dart'
    show MemoryVault, access, oldRefresh, sessionBody;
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

    test('clasifica qué fallos de cancelación dejan el resultado en duda', () {
      for (final error in const [
        Failure(Problem.http, 404),
        Failure(Problem.http, 409),
        Failure(Problem.http, 500),
        Failure(Problem.http, 503),
        Failure(Problem.timeout),
        Failure(Problem.connection),
        Failure(Problem.invalidData),
      ]) {
        expect(cancelOutcomeUncertain(error), isTrue, reason: '$error');
      }
      expect(cancelOutcomeUncertain(const Failure(Problem.http, 403)), isFalse);
      expect(cancelOutcomeUncertain(const Failure(Problem.http, 400)), isFalse);
    });

    test(
      'la conexión perdida al cancelar relee el detalle sin repetir el POST',
      () async {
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
        final container = ProviderContainer(
          retry: (_, _) => null,
          overrides: [sessionProvider.overrideWith(() => session)],
        );
        addTearDown(container.dispose);
        final detail = container.listen(
          myBookingDetailProvider(upcomingId),
          (_, _) {},
        );
        addTearDown(detail.close);
        expect(
          (await container.read(myBookingDetailProvider(upcomingId).future))
              .status,
          'confirmed',
        );
        await expectLater(
          container.read(bookingActionsProvider).cancel(upcomingId),
          throwsA(isA<Failure>()),
        );
        expect(
          (await container.read(myBookingDetailProvider(upcomingId).future))
              .status,
          'cancelled',
        );
        expect(detailCalls, 2);
        expect(session.posts, hasLength(1));
      },
    );
  });

  group('MyBookingsViewModel', () {
    test(
      'al cambiar de usuario se descartan los datos de la sesión anterior',
      () async {
        var activeUser = 'user-1';
        var calls = 0;
        final session = FakeSession(Role.customer)
          ..onGet = (path, params) async {
            calls++;
            return bookingsPageJson([
              bookingJson(
                id: activeUser == 'user-1' ? upcomingId : historyId,
                publicCode: 'RES-$calls',
              ),
            ]);
          };
        final container = ProviderContainer(
          retry: (_, _) => null,
          overrides: [sessionProvider.overrideWith(() => session)],
        );
        addTearDown(container.dispose);
        final subscription = container.listen(myBookingsProvider, (_, _) {});
        addTearDown(subscription.close);
        final scope = container.listen(bookingSessionScopeProvider, (_, _) {});
        addTearDown(scope.close);
        final first = await container.read(myBookingsProvider.future);
        expect(first.items.single.id, upcomingId);
        activeUser = 'user-2';
        session.switchUser('user-2');
        await Future<void>.delayed(Duration.zero);
        final second = await container.read(myBookingsProvider.future);
        expect(second.items.single.id, historyId);
        expect(calls, 2);
      },
    );

    test('descarta la paginación que llega después de actualizar', () async {
      final repository = _ControlledRepository();
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [myBookingsRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(myBookingsProvider, (_, _) {});
      addTearDown(subscription.close);
      final initial = container.read(myBookingsProvider.future);
      repository.first.complete(
        MyBookingsResult(
          items: [MyBooking.fromJson(bookingJson())],
          nextCursor: 'cursor-2',
          hasMore: true,
        ),
      );
      await initial;
      final notifier = container.read(myBookingsProvider.notifier);
      final loadingMore = notifier.loadMore();
      final refreshing = notifier.refresh();
      repository.refreshed.complete(
        MyBookingsResult(
          items: [MyBooking.fromJson(bookingJson(status: 'cancelled'))],
          nextCursor: null,
          hasMore: false,
        ),
      );
      await refreshing;
      repository.next.complete(
        MyBookingsResult(
          items: [
            MyBooking.fromJson(
              bookingJson(
                id: historyId,
                status: 'cancelled',
                spaceName: 'Vieja',
              ),
            ),
          ],
          nextCursor: null,
          hasMore: false,
        ),
      );
      await loadingMore;
      final state = container.read(myBookingsProvider).requireValue;
      expect(repository.calls, [null, 'cursor-2', null]);
      expect(state.items, hasLength(1));
      expect(state.items.single.status, 'cancelled');
      expect(state.items.single.spaceName, 'Cancha Norte');
      expect(state.hasMore, isFalse);
    });

    test(
      'no pagina con el cursor anterior durante una actualización',
      () async {
        final repository = _ControlledRepository();
        final container = ProviderContainer(
          retry: (_, _) => null,
          overrides: [
            myBookingsRepositoryProvider.overrideWithValue(repository),
          ],
        );
        addTearDown(container.dispose);
        final subscription = container.listen(myBookingsProvider, (_, _) {});
        addTearDown(subscription.close);
        final initial = container.read(myBookingsProvider.future);
        repository.first.complete(
          MyBookingsResult(
            items: [MyBooking.fromJson(bookingJson())],
            nextCursor: 'cursor-2',
            hasMore: true,
          ),
        );
        await initial;
        final notifier = container.read(myBookingsProvider.notifier);
        final refreshing = notifier.refresh();
        // Mientras la actualización está en curso, `state.value` conserva la
        // lista anterior: no debe pedirse la página con el cursor viejo.
        final loadingMore = notifier.loadMore();
        repository.next.complete(
          MyBookingsResult(
            items: [
              MyBooking.fromJson(
                bookingJson(
                  id: historyId,
                  status: 'completed',
                  spaceName: 'Vieja',
                ),
              ),
            ],
            nextCursor: 'cursor-3',
            hasMore: true,
          ),
        );
        repository.refreshed.complete(
          MyBookingsResult(
            items: [
              MyBooking.fromJson(
                bookingJson(status: 'cancelled', spaceName: 'Cancha Nueva'),
              ),
            ],
            nextCursor: 'cursor-3',
            hasMore: true,
          ),
        );
        await refreshing;
        await loadingMore;
        final state = container.read(myBookingsProvider).requireValue;
        expect(repository.calls, [null, null]);
        expect(state.items, hasLength(1));
        expect(state.items.single.status, 'cancelled');
        expect(state.items.single.spaceName, 'Cancha Nueva');
        expect(state.nextCursor, 'cursor-3');
        expect(state.hasMore, isTrue);
      },
    );
  });

  group('sesión autenticada', () {
    test(
      'repite una vez tras renovar un 401 y conserva los encabezados',
      () async {
        final harness = _SessionHarness(1);
        final vm = await harness.vm();
        final cancelled = await vm.post<Object?>(
          cancelPath,
          const <String, Object?>{},
          headers: {'Idempotency-Key': 'clave-7'},
        );
        expect(MyBooking.fromJson(cancelled as Json).status, 'cancelled');
        final cancels = harness.paths(cancelPath);
        expect(cancels, hasLength(2));
        expect(
          cancels.every((r) => r.headers['Idempotency-Key'] == 'clave-7'),
          isTrue,
        );
        expect(cancels.last.headers['Authorization'], 'Bearer $access');
        expect(harness.paths('auth/refresh'), hasLength(1));
      },
    );

    test(
      'no encadena otra renovación si el 401 persiste tras renovar',
      () async {
        final harness = _SessionHarness(-1);
        final vm = await harness.vm();
        for (var attempt = 0; attempt < 2; attempt++) {
          await expectLater(
            vm.post<Object?>(cancelPath, const <String, Object?>{}),
            throwsA(isA<Failure>()),
          );
        }
        expect(harness.paths('auth/refresh'), hasLength(1));
        expect(harness.paths(cancelPath), hasLength(3));
      },
    );
  });
}

class _ControlledRepository extends MyBookingsRepository {
  _ControlledRepository() : super(FakeSession(Role.customer));

  final calls = <String?>[];
  final first = Completer<MyBookingsResult>();
  final next = Completer<MyBookingsResult>();
  final refreshed = Completer<MyBookingsResult>();
  var _started = false;

  @override
  Future<MyBookingsResult> list({int limit = 20, String? cursor}) {
    calls.add(cursor);
    if (cursor != null) return next.future;
    if (!_started) {
      _started = true;
      return first.future;
    }
    return refreshed.future;
  }
}

class _SessionHarness {
  _SessionHarness(this._cancelFails) {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1/'))
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            var status = 200;
            Object? data;
            switch (options.path) {
              case 'auth/refresh':
                data = sessionBody();
              case 'me/establishments':
                data = [
                  {'groups': <String>[], 'status': 'active'},
                ];
              case cancelPath:
                _cancels++;
                final fail = _cancelFails < 0 || _cancels <= _cancelFails;
                status = fail ? 401 : 200;
                data = fail
                    ? {'status': 401, 'code': 'UNAUTHORIZED'}
                    : bookingJson(status: 'cancelled');
              default:
                throw StateError('Ruta no simulada: ${options.path}');
            }
            final response = Response<Object?>(
              requestOptions: options,
              data: data,
              statusCode: status,
            );
            if (status == 200) {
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
          },
        ),
      );
    final repository = SessionRepository(
      Api(dio),
      MemoryVault()..value = oldRefresh,
    );
    _container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [repositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(_container.dispose);
  }

  final int _cancelFails;
  final requests = <RequestOptions>[];
  late final ProviderContainer _container;
  var _cancels = 0;

  Future<SessionViewModel> vm() async {
    final vm = _container.read(sessionProvider.notifier);
    await _container.read(sessionProvider.future);
    requests.clear();
    return vm;
  }

  List<RequestOptions> paths(String path) => [
    for (final request in requests)
      if (request.path == path) request,
  ];
}
