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

  Future<Session> login(String email, String password) async {
    final result = await _api.post<Json>('auth/login', {
      'email': email.trim(),
      'password': password,
      'client': 'mobile',
    });
    return _accept(result, rotating: false);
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
    final result = await _api.post<Json>('auth/whatsapp/verify', {
      'phone': phone,
      'code': code.trim(),
      'client': 'mobile',
    });
    return _accept(result, rotating: false);
  }

  Future<Session?> restore() =>
      _renewal ??= _refresh().whenComplete(() => _renewal = null);

  Future<Session?> _refresh() async {
    final token = await _vault.read();
    if (token == null) return null;
    try {
      return await _accept(
        await _api.post<Json>('auth/refresh', {
          'client': 'mobile',
          'refreshToken': token,
        }),
      );
    } on Failure catch (e) {
      if (e.status != 401 && e.status != 403) rethrow;
      await _vault.clear();
      _access = null;
      return null;
    }
  }

  Future<Session> _accept(Json result, {bool rotating = true}) async {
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
    // El servidor ya rotó la credencial. Conservarla antes de otra petición.
    if (rotating) await _vault.save(refresh);
    final groups = await _api.get<List<dynamic>>(
      'me/establishments',
      token: access,
    );
    final role = resolveRole(groups);
    if (!rotating) await _vault.save(refresh);
    _access = access;
    return Session(
      user['id'] as String,
      user['displayName']?.toString() ?? '',
      role,
      expires,
    );
  }

  Future<Json> nearby(Json params) async {
    final access = _access;
    if (access == null) throw const Failure(Problem.http, 401);
    return _api.get<Json>('me/venues', params: params, token: access);
  }

  Future<void> logout() async {
    final token = await _vault.read();
    _access = null;
    await _vault.clear();
    if (token != null) {
      try {
        await _api.post<Object?>('auth/logout', {'refreshToken': token});
      } on Failure {
        /* El cierre local tiene prioridad si no hay conexión. */
      }
    }
  }
}
