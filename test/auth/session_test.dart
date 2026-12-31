import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movil/app/router.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/auth/session_repository.dart';
import 'package:movil/features/auth/session_view_model.dart';
import 'package:movil/features/connection/connection.dart';
import 'package:movil/features/discovery/discovery_repository.dart';

import 'mocks/session_mock.dart';

void main() {
  late MemoryVault vault;
  late MockBackend backend;
  late SessionRepository repository;
  setUp(() {
    vault = MemoryVault();
    backend = MockBackend();
    repository = SessionRepository(backend.api, vault);
  });

  test('envía la contraseña exacta y usa la audiencia móvil', () async {
    final user = await repository.login(' $email ', password);
    expect(user.role, Role.customer);
    expect(backend.requests.first.data, {
      'email': email,
      'password': password,
      'client': 'mobile',
    });
    expect(backend.requests.last.headers['Authorization'], 'Bearer $access');
    expect(vault.value, newRefresh);
    await repository.logout();
    expect(vault.value, isNull);
    expect(backend.requests.last.path, 'auth/logout');
  });
  test('el código de WhatsApp abre sesión y guarda el refresh', () async {
    final session = await repository.loginWithWhatsAppCode(
      '3001234567',
      ' 123456 ',
    );
    expect(session.role, Role.customer);
    expect(backend.requests.first.path, 'auth/whatsapp/verify');
    expect(backend.requests.first.data, {
      'phone': '3001234567',
      'code': '123456',
      'client': 'mobile',
    });
    expect(vault.value, newRefresh);
  });
  test('la solicitud del código envía solo el celular', () async {
    expect(
      await repository.requestWhatsAppCode('3001234567'),
      'Si el celular tiene una cuenta activa, enviamos un código por WhatsApp. Vence en 15 minutos.',
    );
    expect(backend.requests.single.path, 'auth/whatsapp/code');
    expect(backend.requests.single.data, {'phone': '3001234567'});
  });
  test('solo las membresías activas habilitan acceso a gestión', () {
    expect(
      resolveRole([membership('owner', status: 'suspended')]),
      Role.customer,
    );
    expect(resolveRole([membership('staff')]), Role.staff);
    expect(resolveRole([membership('owner'), membership('staff')]), Role.owner);
    expect(() => resolveRole([null]), throwsA(isA<Failure>()));
  });
  test('una renovación concurrente rota una sola vez', () async {
    vault.value = oldRefresh;
    await Future.wait([repository.restore(), repository.restore()]);
    expect(
      backend.requests.where((r) => r.path == 'auth/refresh'),
      hasLength(1),
    );
    expect(vault.value, newRefresh);
  });
  test(
    'el rechazo definitivo de la renovación elimina la credencial',
    () async {
      vault.value = oldRefresh;
      backend.error = 401;
      expect(await repository.restore(), isNull);
      expect(vault.value, isNull);
    },
  );
  test('un fallo temporal permite reintentar desde el view model', () async {
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [repositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    vault.value = oldRefresh;
    backend.error = 503;
    expect(container.read(sessionProvider).isLoading, isTrue);
    await expectLater(
      container.read(sessionProvider.future),
      throwsA(isA<Failure>()),
    );
    expect(container.read(sessionProvider).hasError, isTrue);
    expect(vault.value, oldRefresh);
    backend.error = null;
    await container.read(sessionProvider.notifier).refresh();
    expect(container.read(sessionProvider).requireValue?.role, Role.customer);
  });
  test('bloquea rutas por rol y exige ubicación antes del inicio', () {
    expect(redirectFor('/dueno', const AsyncData(null), false), '/login');
    final client = AsyncData(session(Role.customer));
    expect(redirectFor('/dueno', client, false), '/ubicacion');
    expect(redirectFor('/administrador', client, true), '/inicio');
    expect(
      redirectFor('/inicio', AsyncData(session(Role.owner)), true),
      '/dueno',
    );
    expect(
      redirectFor('/dueno', AsyncData(session(Role.staff)), false),
      '/administrador',
    );
    expect(redirectFor('/dueno', const AsyncLoading(), false), '/');
  });
  test('comprueba los métodos de acceso sin enviar credenciales', () async {
    expect(await ConnectionRepository(backend.api).check(), isTrue);
    expect(
      backend.requests.single.headers.containsKey('Authorization'),
      isFalse,
    );
  });
  for (final type in [
    DioExceptionType.connectionError,
    DioExceptionType.receiveTimeout,
  ]) {
    test('clasifica $type sin exponer la respuesta', () async {
      backend.network = type;
      await expectLater(
        ConnectionRepository(backend.api).check(),
        throwsA(
          isA<Failure>().having(
            (e) => e.kind,
            'tipo',
            type == DioExceptionType.connectionError
                ? Problem.connection
                : Problem.timeout,
          ),
        ),
      );
    });
  }
  test('la selección manual omite las distancias', () {
    expect(parseVenues(feed(), nearby: false).single.distance, isNull);
    expect(parseVenues(feed(), nearby: true).single.distance, isNotNull);
  });

  test('un ingreso sin rol verificado no persiste la sesión', () async {
    backend.failRoute = 'me/establishments';
    backend.error = 503;
    await expectLater(
      repository.login(email, password),
      throwsA(isA<Failure>()),
    );
    expect(vault.value, isNull);
  });
  test('una renovación interrumpida conserva el token recién rotado', () async {
    vault.value = oldRefresh;
    backend.failRoute = 'me/establishments';
    backend.error = 503;
    await expectLater(repository.restore(), throwsA(isA<Failure>()));
    expect(vault.value, newRefresh);
  });
  test('cerrar sesión borra la credencial aunque no haya red', () async {
    await repository.login(email, password);
    backend.network = DioExceptionType.connectionError;
    await repository.logout();
    expect(vault.value, isNull);
  });
  test('producción rechaza HTTP incluso en localhost', () {
    expect(
      () => AppConfig(Environment.production, 'http://localhost'),
      throwsFormatException,
    );
  });

  test('una respuesta 401 repetida no produce renovaciones en bucle', () async {
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [repositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    vault.value = oldRefresh;
    await container.read(sessionProvider.future);
    backend.failRoute = 'me/venues';
    backend.error = 401;
    final vm = container.read(sessionProvider.notifier);
    for (var attempt = 0; attempt < 2; attempt++) {
      await expectLater(vm.nearby({}), throwsA(isA<Failure>()));
    }
    expect(
      backend.requests.where((r) => r.path == 'auth/refresh'),
      hasLength(2),
    );
  });

  test(
    'al renovar conserva la ciudad y al cerrar sesión la descarta',
    () async {
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [repositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);
      vault.value = oldRefresh;
      await container.read(sessionProvider.future);
      container.read(areaProvider.notifier).select((
        city: city,
        latitude: null,
        longitude: null,
      ));
      await container.read(sessionProvider.notifier).refresh();
      expect(container.read(areaProvider)?.city, city);
      await container.read(sessionProvider.notifier).logout();
      expect(container.read(areaProvider), isNull);
    },
  );
}
