import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum Environment { development, testing, production }

const _localHosts = ['10.0.2.2', '127.0.0.1', 'localhost'];

class AppConfig {
  AppConfig(this.environment, String url, {String webUrl = ''})
    : base = Uri.parse(url),
      webBase = Uri.parse(webUrl) {
    final local =
        environment == Environment.development &&
        _localHosts.contains(base.host);
    if (base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        !(base.scheme == 'https' || (local && base.scheme == 'http'))) {
      throw const FormatException('Configura API_BASE_URL para este entorno.');
    }
    if (webBase.toString().isNotEmpty) {
      final localWeb =
          environment == Environment.development &&
          _localHosts.contains(webBase.host);
      if (webBase.host.isEmpty ||
          webBase.userInfo.isNotEmpty ||
          webBase.hasQuery ||
          webBase.hasFragment ||
          !(webBase.scheme == 'https' ||
              (localWeb && webBase.scheme == 'http'))) {
        throw const FormatException('Configura WEB_APP_URL para este entorno.');
      }
    }
  }
  final Environment environment;
  final Uri base;

  /// Base del portal web de Global Sport; se usa para abrir el pago de una
  /// reserva con tarjeta. Nunca incluye credenciales ni parámetros.
  final Uri webBase;
  String get url => '${base.toString().replaceFirst(RegExp(r'/+$'), '')}/';

  /// Enlace del portal para pagar una reserva propia:
  /// `WEB_APP_URL/pagar/reserva/:bookingId`, sin credenciales en la URL.
  Uri bookingPaymentUri(String bookingId) {
    final id = bookingId.trim();
    if (id.isEmpty) {
      throw const FormatException('La reserva no es válida.');
    }
    if (webBase.host.isEmpty) {
      throw const FormatException('Configura WEB_APP_URL para este entorno.');
    }
    final basePath = webBase.path.replaceFirst(RegExp(r'/+$'), '');
    return Uri(
      scheme: webBase.scheme,
      host: webBase.host,
      port: webBase.hasPort ? webBase.port : null,
      path: '$basePath/pagar/reserva/${Uri.encodeComponent(id)}',
    );
  }
}

final configProvider = Provider<AppConfig>(
  (ref) => throw StateError('Falta configurar la app.'),
);

final apiProvider = Provider<Api>((ref) {
  const timeout = Duration(seconds: 15);
  final dio = Dio(
    BaseOptions(
      baseUrl: ref.watch(configProvider).url,
      connectTimeout: timeout,
      sendTimeout: timeout,
      receiveTimeout: timeout,
      followRedirects: false,
      headers: {'Accept': 'application/json'},
    ),
  );
  ref.onDispose(() => dio.close(force: true));
  return Api(dio);
});

typedef Json = Map<String, dynamic>;

enum Problem { connection, timeout, http, invalidData, storage }

class Failure implements Exception {
  const Failure(this.kind, [this.status, this.code]);
  final Problem kind;
  final int? status;

  /// Código de negocio que devuelve la API en el cuerpo del error, p. ej.
  /// `SLOT_TAKEN` o `IDEMPOTENCY_KEY_REUSED`.
  final String? code;
  String get message => switch (kind) {
    Problem.timeout => 'La solicitud tardó demasiado. Intenta de nuevo.',
    Problem.connection => 'No hay conexión con el servidor. Revisa tu red.',
    Problem.storage =>
      'No se pudo acceder al almacenamiento seguro del dispositivo.',
    Problem.invalidData => 'La respuesta del servidor está incompleta.',
    Problem.http => switch (status) {
      401 => 'Tu sesión venció. Vuelve a ingresar.',
      403 => 'Tu cuenta no tiene acceso a esta opción.',
      429 => 'Has hecho varios intentos. Espera un momento.',
      _ => 'No se pudo completar la solicitud. Intenta de nuevo.',
    },
  };
}

String errorMessage(Object? error) =>
    error is Failure ? error.message : 'No pudimos completar la operación.';

String? _problemCode(Object? data) {
  if (data is! Map) return null;
  final code = data['code'];
  return code is String && code.trim().isNotEmpty ? code : null;
}

class Api {
  Api(this._dio);
  final Dio _dio;
  Future<T> get<T>(
    String path, {
    String? token,
    Json? params,
    Map<String, String>? headers,
  }) => _send<T>(path, token: token, params: params, headers: headers);
  Future<T> post<T>(
    String path,
    Json body, {
    String? token,
    Map<String, String>? headers,
  }) => _send<T>(path, token: token, body: body, headers: headers);

  Future<T> _send<T>(
    String path, {
    String? token,
    Json? params,
    Json? body,
    Map<String, String>? headers,
  }) async {
    final uri = Uri.parse(path);
    if (uri.isAbsolute ||
        uri.hasAuthority ||
        path.startsWith('/') ||
        path.contains('..')) {
      throw ArgumentError('La ruta debe ser relativa a la API.');
    }
    try {
      final response = await _dio.request<Object?>(
        path,
        data: body,
        queryParameters: params,
        options: Options(
          method: body == null ? 'GET' : 'POST',
          headers: {
            if (token != null) 'Authorization': 'Bearer $token',
            ...?headers,
          },
        ),
      );
      final value = response.data;
      if (value is T) return value;
      throw const Failure(Problem.invalidData);
    } on DioException catch (e) {
      throw switch (e.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout => const Failure(Problem.timeout),
        DioExceptionType.badResponse => Failure(
          Problem.http,
          e.response?.statusCode,
          _problemCode(e.response?.data),
        ),
        _ => const Failure(Problem.connection),
      };
    }
  }
}
