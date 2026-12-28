import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum Environment { development, testing, production }

class AppConfig {
  AppConfig(this.environment, String url) : base = Uri.parse(url) {
    final local =
        environment == Environment.development &&
        const ['10.0.2.2', '127.0.0.1', 'localhost'].contains(base.host);
    if (base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        !(base.scheme == 'https' || (local && base.scheme == 'http'))) {
      throw const FormatException('Configura API_BASE_URL para este entorno.');
    }
  }
  final Environment environment;
  final Uri base;
  String get url => '${base.toString().replaceFirst(RegExp(r'/+$'), '')}/';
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
  const Failure(this.kind, [this.status]);
  final Problem kind;
  final int? status;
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

class Api {
  Api(this._dio);
  final Dio _dio;
  Future<T> get<T>(String path, {String? token, Json? params}) =>
      _send<T>(path, token: token, params: params);
  Future<T> post<T>(String path, Json body) => _send<T>(path, body: body);

  Future<T> _send<T>(
    String path, {
    String? token,
    Json? params,
    Json? body,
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
          headers: {if (token != null) 'Authorization': 'Bearer $token'},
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
        ),
        _ => const Failure(Problem.connection),
      };
    }
  }
}
