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
  bool failRefresh = false;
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
                if (failRefresh) {
                  handler.reject(
                    DioException(
                      requestOptions: options,
                      type: DioExceptionType.connectionError,
                    ),
                  );
                  return;
                }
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
    final expectation = expectLater(
      loggingIn,
      throwsA(isA<Failure>().having((f) => f.status, 'status', 401)),
    );
    await started.future;
    final loggingOut = repository.logout();
    hold.complete();
    await expectation;
    await loggingOut;
    expect(inner.value, isNull);
    await expectLater(
      repository.authedGet<Json>('me/bookings'),
      throwsA(isA<Failure>().having((f) => f.status, 'status', 401)),
    );
  });

  test(
    'dos solicitudes con 401 comparten una renovación y reintentan',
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
      final refreshStarted = Completer<void>();
      final refreshHold = Completer<void>();
      backend.refreshStarted = refreshStarted;
      backend.refreshHold = refreshHold;
      final tokens = <String>[];
      backend.onBookings = (options) async {
        final token = options.headers['Authorization'] as String? ?? '';
        tokens.add(token);
        if (tokens.length <= 2) {
          return (status: 401, data: {'status': 401, 'code': 'UNAUTHORIZED'});
        }
        return (
          status: 200,
          data: {'items': <Json>[], 'nextCursor': null, 'hasMore': false},
        );
      };
      final first = vm.get<Object?>('me/bookings');
      final second = vm.get<Object?>('me/bookings');
      await refreshStarted.future;
      refreshHold.complete();
      await Future.wait([first, second]);
      expect(backend.refreshes, 2);
      expect(tokens, hasLength(4));
      expect(
        tokens.skip(2).every((token) => token == 'Bearer access-2'),
        isTrue,
      );
    },
  );

  test(
    'una renovación iniciada antes de cerrar sesión no guarda acceso',
    () async {
      final inner = MemoryVault();
      final vault = _DelayedReadVault(inner, 'refresh-viejo');
      final repository = SessionRepository(_Backend().api, vault);
      final started = Completer<void>();
      final hold = Completer<void>();
      vault.readStarted = started;
      vault.readHold = hold;
      final restoring = repository.restore();
      await started.future;
      final loggingOut = repository.logout();
      hold.complete();
      await loggingOut;
      expect(await restoring, isNull);
      expect(inner.value, isNull);
      await expectLater(
        repository.authedGet<Json>('me/bookings'),
        throwsA(isA<Failure>().having((f) => f.status, 'status', 401)),
      );
    },
  );

  test(
    'una renovación silenciosa fallida conserva la sesión y permite reintentar',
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
      final initial = container.read(sessionProvider).value;
      backend.failRefresh = true;
      await vm.refresh();
      final failed = container.read(sessionProvider);
      expect(failed.hasError, isFalse);
      expect(failed.value, same(initial));
      expect(vault.value, isNotNull);
      backend.failRefresh = false;
      final tokens = <String>[];
      backend.onBookings = (options) async {
        tokens.add(options.headers['Authorization'] as String? ?? '');
        if (tokens.length == 1) {
          return (status: 401, data: {'status': 401, 'code': 'UNAUTHORIZED'});
        }
        return (
          status: 200,
          data: {'items': <Json>[], 'nextCursor': null, 'hasMore': false},
        );
      };
      expect(await vm.get<Object?>('me/bookings'), isA<Json>());
      expect(tokens, ['Bearer access-1', 'Bearer access-3']);
      expect(container.read(sessionProvider).value, isNot(same(initial)));
      expect(backend.refreshes, 3);
    },
  );

  test('un 401 con renovación fallida no publica error de sesión', () async {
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
    final initial = container.read(sessionProvider).value;
    backend.failRefresh = true;
    backend.onBookings = (options) async =>
        (status: 401, data: {'status': 401, 'code': 'UNAUTHORIZED'});
    await expectLater(
      vm.get<Object?>('me/bookings'),
      throwsA(isA<Failure>().having((f) => f.status, 'status', 401)),
    );
    final failed = container.read(sessionProvider);
    expect(failed.hasError, isFalse);
    expect(failed.value, same(initial));
    expect(backend.refreshes, 2);
  });

  test(
    'un fallo del temporizador no bloquea las renovaciones siguientes',
    () async {
      ({int status, Object? data}) unauthorized() =>
          (status: 401, data: {'status': 401, 'code': 'UNAUTHORIZED'});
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
      backend.onBookings = (options) async => unauthorized();

      // Un 401 que se repite tras renovar deja activo el bloqueo.
      await expectLater(
        vm.get<Object?>('me/bookings'),
        throwsA(isA<Failure>().having((f) => f.status, 'status', 401)),
      );
      expect(backend.refreshes, 2);
      await expectLater(
        vm.get<Object?>('me/bookings'),
        throwsA(isA<Failure>().having((f) => f.status, 'status', 401)),
      );
      expect(backend.refreshes, 2);

      // El temporizador renueva en silencio y falla de forma transitoria.
      backend.failRefresh = true;
      await vm.refresh();
      expect(container.read(sessionProvider).hasError, isFalse);
      expect(backend.refreshes, 3);

      // El siguiente 401 vuelve a renovar y la solicitud responde.
      backend.failRefresh = false;
      backend.onBookings = (options) async {
        final token = options.headers['Authorization'] as String? ?? '';
        if (token == 'Bearer access-2') return unauthorized();
        return (
          status: 200,
          data: {'items': <Json>[], 'nextCursor': null, 'hasMore': false},
        );
      };
      expect(await vm.get<Object?>('me/bookings'), isA<Json>());
      expect(backend.refreshes, 4);
    },
  );
}

class _DelayedReadVault implements Vault {
  _DelayedReadVault(this._inner, this.token);
  final MemoryVault _inner;
  final String token;
  Completer<void>? readStarted;
  Completer<void>? readHold;
  var _first = true;

  @override
  Future<String?> read() async {
    if (_first) {
      _first = false;
      final started = readStarted;
      if (started != null && !started.isCompleted) started.complete();
      final hold = readHold;
      if (hold != null) await hold.future;
      return token;
    }
    return _inner.read();
  }

  @override
  Future<void> save(String value) => _inner.save(value);

  @override
  Future<void> clear() => _inner.clear();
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
