import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/auth/session_repository.dart';
import 'package:movil/features/auth/session_view_model.dart';

import 'mocks/session_mock.dart' show MemoryVault, oldRefresh;

typedef _Answer = ({int status, Object? data});

class _Backend {
  final requests = <RequestOptions>[];
  int refreshes = 0;
  Completer<void>? refreshHold;
  Completer<void>? refreshStarted;
  Future<_Answer> Function(RequestOptions options)? onBookings;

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
                final started = refreshStarted;
                if (started != null && !started.isCompleted) started.complete();
                final hold = refreshHold;
                if (hold != null) await hold.future;
                _reply(handler, options, 200, _session(access));
              case 'me/establishments':
                _reply(handler, options, 200, [
                  {'groups': <String>[], 'status': 'active'},
                ]);
              case 'auth/logout':
                _reply(handler, options, 200, null);
              case 'auth/login':
                _reply(handler, options, 200, _session('access-login'));
              default:
                final responder = onBookings;
                if (responder == null) {
                  throw StateError('Ruta no simulada: ${options.path}');
                }
                final answer = await responder(options);
                _reply(handler, options, answer.status, answer.data);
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
}

void main() {
  test(
    'cerrar sesión durante una renovación descarta la sesión pendiente',
    () async {
      final backend = _Backend();
      final vault = MemoryVault()..value = oldRefresh;
      final repository = SessionRepository(backend.api, vault);
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [repositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);
      await container.read(sessionProvider.future);
      final vm = container.read(sessionProvider.notifier);
      final started = Completer<void>();
      final hold = Completer<void>();
      backend.refreshStarted = started;
      backend.refreshHold = hold;
      final renewing = vm.refresh();
      await started.future;
      await vm.logout();
      expect(container.read(sessionProvider).value, isNull);
      expect(vault.value, isNull);
      hold.complete();
      await renewing;
      expect(container.read(sessionProvider).value, isNull);
      expect(vault.value, isNull);
      await expectLater(
        repository.authedGet<Json>('me/bookings'),
        throwsA(isA<Failure>().having((f) => f.status, 'status', 401)),
      );
    },
  );

  test(
    'un 401 tras otra renovación del mismo usuario reintenta una vez',
    () async {
      final backend = _Backend();
      final vault = MemoryVault()..value = oldRefresh;
      final repository = SessionRepository(backend.api, vault);
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [repositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);
      await container.read(sessionProvider.future);
      final vm = container.read(sessionProvider.notifier);
      backend.requests.clear();
      final started = Completer<void>();
      final hold = Completer<void>();
      var calls = 0;
      backend.onBookings = (options) async {
        calls++;
        if (calls == 1) {
          started.complete();
          await hold.future;
          return (status: 401, data: {'status': 401, 'code': 'UNAUTHORIZED'});
        }
        return (
          status: 200,
          data: {'items': <Json>[], 'nextCursor': null, 'hasMore': false},
        );
      };
      final pending = vm.get<Object?>('me/bookings');
      await started.future;
      await vm.refresh();
      hold.complete();
      expect(await pending, isA<Json>());
      final bookingRequests = [
        for (final request in backend.requests)
          if (request.path == 'me/bookings') request,
      ];
      expect(bookingRequests, hasLength(2));
      expect(bookingRequests.first.headers['Authorization'], 'Bearer access-1');
      expect(bookingRequests.last.headers['Authorization'], 'Bearer access-2');
      expect(backend.refreshes, 2);
    },
  );

  test('un login pendiente no restaura el acceso tras cerrar sesión', () async {
    final backend = _Backend();
    final inner = MemoryVault();
    final vault = _DelayedSaveVault(inner);
    final repository = SessionRepository(backend.api, vault);
    final started = Completer<void>();
    final hold = Completer<void>();
    vault.saveStarted = started;
    vault.saveHold = hold;
    final loggingIn = repository.login('cliente@example.test', 'clave');
    await started.future;
    await repository.logout();
    hold.complete();
    await expectLater(
      loggingIn,
      throwsA(isA<Failure>().having((f) => f.status, 'status', 401)),
    );
    expect(inner.value, isNull);
    await expectLater(
      repository.authedGet<Json>('me/bookings'),
      throwsA(isA<Failure>().having((f) => f.status, 'status', 401)),
    );
  });
}

class _DelayedSaveVault implements Vault {
  _DelayedSaveVault(this._inner);
  final MemoryVault _inner;
  Completer<void>? saveStarted;
  Completer<void>? saveHold;

  @override
  Future<String?> read() => _inner.read();

  @override
  Future<void> save(String token) async {
    final started = saveStarted;
    if (started != null && !started.isCompleted) started.complete();
    final hold = saveHold;
    if (hold != null) await hold.future;
    await _inner.save(token);
  }

  @override
  Future<void> clear() => _inner.clear();
}
