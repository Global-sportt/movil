import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/api.dart';

enum Role { customer, staff, owner }

class Session {
  const Session(this.id, this.name, this.role, this.expires);
  final String id;
  final String name;
  final Role role;
  final DateTime expires;
}

abstract interface class Vault {
  Future<String?> read();
  Future<void> save(String token);
  Future<void> clear();
}

class SecureVault implements Vault {
  SecureVault(this.key);
  final String key;
  final _storage = const FlutterSecureStorage();
  Future<T> _run<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on Exception {
      throw const Failure(Problem.storage);
    }
  }

  @override
  Future<String?> read() => _run(() => _storage.read(key: key));
  @override
  Future<void> save(String token) =>
      _run(() => _storage.write(key: key, value: token));
  @override
  Future<void> clear() => _run(() => _storage.delete(key: key));
}

final vaultProvider = Provider<Vault>((ref) {
  final config = ref.watch(configProvider);
  return SecureVault(
    'session.${config.environment.name}.${Uri.encodeComponent(config.url)}',
  );
});

final repositoryProvider = Provider(
  (ref) => SessionRepository(ref.watch(apiProvider), ref.watch(vaultProvider)),
);

Role resolveRole(List<dynamic> memberships) {
  var result = Role.customer;
  for (final item in memberships) {
    if (item is! Json || item['status'] is! String) {
      throw const Failure(Problem.invalidData);
    }
    if (item['status'] != 'active') continue;
    final groups = item['groups'];
    if (groups is! List<dynamic> || groups.any((g) => g is! String)) {
      throw const Failure(Problem.invalidData);
    }
    if (groups.contains('owner')) result = Role.owner;
    if (groups.contains('staff') && result != Role.owner) result = Role.staff;
  }
  return result;
}

class SessionRepository {
  SessionRepository(this._api, this._vault);
  final Api _api;
  final Vault _vault;
  String? _access;
  Future<Session?>? _renewal;

  /// Generación de sesión: un cierre o inicio de sesión invalida renovaciones
  /// y aceptaciones que sigan en curso.
  int _generation = 0;

  /// Cola de operaciones sobre el almacén: las escrituras y limpiezas se
  /// serializan y comprueban la generación dentro de la cola.
  Future<void> _storage = Future<void>.value();

  Future<T> _serialize<T>(Future<T> Function() action) {
    final task = _storage.then((_) => action());
    _storage = task.then<void>((_) {}, onError: (_, _) {});
    return task;
  }

  Future<String?> _storedToken() => _serialize(_vault.read);

  /// Guarda el token solo si la generación sigue vigente dentro de la cola.
  Future<bool> _persist(int generation, String token) => _serialize(() async {
    if (generation != _generation) return false;
    await _vault.save(token);
    return true;
  });

  Future<Session> login(String email, String password) async {
    _generation++;
    _renewal = null;
    final generation = _generation;
    final result = await _api.post<Json>('auth/login', {
      'email': email.trim(),
      'password': password,
      'client': 'mobile',
    });
    return _accept(result, generation: generation, rotating: false);
  }

  Future<void> forgot(String email) async {
    await _api.post<Json>('auth/password/forgot', {'email': email.trim()});
  }

  /// Pide a la API un código de un solo uso por WhatsApp para el celular.
  ///
  /// `POST auth/whatsapp/code` recibe solo el celular y responde 202 con un
  /// mensaje genérico: no revela si el número tiene cuenta. El código vence a
  /// los 15 minutos y se valida en `POST auth/whatsapp/verify`.
  Future<String> requestWhatsAppCode(String phone) async {
    final result = await _api.post<Json>('auth/whatsapp/code', {
      'phone': phone,
    });
    final message = result['message'];
    return message is String && message.trim().isNotEmpty
        ? message
        : 'Si el celular tiene una cuenta activa, enviamos un código por WhatsApp.';
  }

  /// Valida el código de WhatsApp y abre la sesión igual que el login.
  ///
  /// `POST auth/whatsapp/verify` con `{ phone, code, client: 'mobile' }`
  /// responde la misma sesión que `auth/login` (access token, refresh token y
  /// usuario).
  Future<Session> loginWithWhatsAppCode(String phone, String code) async {
    _generation++;
    _renewal = null;
    final generation = _generation;
    final result = await _api.post<Json>('auth/whatsapp/verify', {
      'phone': phone,
      'code': code.trim(),
      'client': 'mobile',
    });
    return _accept(result, generation: generation, rotating: false);
  }

  Future<Session?> restore() {
    final pending = _renewal;
    if (pending != null) return pending;
    late final Future<Session?> future;
    future = _refresh().whenComplete(() {
      if (identical(_renewal, future)) _renewal = null;
    });
    _renewal = future;
    return future;
  }

  Future<Session?> _refresh() async {
    final generation = _generation;
    final token = await _storedToken();
    if (token == null || generation != _generation) return null;
    try {
      return await _accept(
        await _api.post<Json>('auth/refresh', {
          'client': 'mobile',
          'refreshToken': token,
        }),
        generation: generation,
      );
    } on Failure catch (e) {
      if (e.status != 401 && e.status != 403) rethrow;
      if (generation == _generation) {
        _access = null;
        await _serialize(() async {
          if (generation == _generation) await _vault.clear();
        });
      }
      return null;
    }
  }

  Future<Session> _accept(
    Json result, {
    required int generation,
    bool rotating = true,
  }) async {
    final user = result['user'];
    final refresh = result['refreshToken'];
    final access = result['accessToken'];
    final expires = DateTime.tryParse(
      result['accessTokenExpiresAt']?.toString() ?? '',
    );
    if (user is! Json ||
        user['id'] is! String ||
        user['status'] != 'active' ||
        refresh is! String ||
        refresh.isEmpty ||
        access is! String ||
        access.isEmpty ||
        expires == null ||
        !expires.isAfter(DateTime.now())) {
      throw const Failure(Problem.invalidData);
    }
    // Un cierre de sesión durante la petición invalida este resultado.
    if (generation != _generation) throw const Failure(Problem.http, 401);
    // El servidor ya rotó la credencial. Conservarla antes de otra petición.
    if (rotating) {
      final saved = await _persist(generation, refresh);
      if (!saved || generation != _generation) {
        throw const Failure(Problem.http, 401);
      }
    }
    final groups = await _api.get<List<dynamic>>(
      'me/establishments',
      token: access,
    );
    final role = resolveRole(groups);
    if (generation != _generation) throw const Failure(Problem.http, 401);
    if (!rotating) {
      final saved = await _persist(generation, refresh);
      if (!saved || generation != _generation) {
        throw const Failure(Problem.http, 401);
      }
    }
    if (generation != _generation) throw const Failure(Problem.http, 401);
    _access = access;
    return Session(
      user['id'] as String,
      user['displayName']?.toString() ?? '',
      role,
      expires,
    );
  }

  Future<Json> nearby(Json params) async =>
      authedGet<Json>('me/venues', params: params);

  /// GET con la sesión vigente; la app lo expone a través del view model para
  /// renovar el access token una sola vez si la API responde 401.
  Future<T> authedGet<T>(String path, {Json? params}) async {
    final access = _access;
    if (access == null) throw const Failure(Problem.http, 401);
    return _api.get<T>(path, params: params, token: access);
  }

  /// POST con la sesión vigente y encabezados propios (p. ej. Idempotency-Key).
  Future<T> authedPost<T>(
    String path,
    Json body, {
    Map<String, String>? headers,
  }) async {
    final access = _access;
    if (access == null) throw const Failure(Problem.http, 401);
    return _api.post<T>(path, body, token: access, headers: headers);
  }

  Future<void> logout() async {
    _generation++;
    _access = null;
    _renewal = null;
    final token = await _serialize(() async {
      final value = await _vault.read();
      await _vault.clear();
      return value;
    });
    if (token != null) {
      try {
        await _api.post<Object?>('auth/logout', {'refreshToken': token});
      } on Failure {
        /* El cierre local tiene prioridad si no hay conexión. */
      }
    }
  }
}
