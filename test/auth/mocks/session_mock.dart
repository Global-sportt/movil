import 'package:dio/dio.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/auth/session_repository.dart';

final testing = AppConfig(
  Environment.testing,
  'https://api.example.test/api/v1/',
  webUrl: 'https://app.example.test',
);
const email = 'cliente@example.test';
const password = '  clave-ñ¹  ';
const oldRefresh = 'refresh-token-de-prueba-anterior';
const newRefresh = 'refresh-token-de-prueba-renovado';
const access = 'access-de-prueba';
const userId = 'user-test';
const city = 'Cali';
const venue = 'Cancha Central';

Json sessionBody() => {
  'user': {'id': userId, 'displayName': 'Alex', 'status': 'active'},
  'accessToken': access,
  'refreshToken': newRefresh,
  'accessTokenExpiresAt': DateTime.now()
      .toUtc()
      .add(const Duration(minutes: 15))
      .toIso8601String(),
};
Session session(Role role) => Session(
  userId,
  'Alex',
  role,
  DateTime.now().add(const Duration(minutes: 15)),
);
Json membership(String group, {String status = 'active'}) => {
  'groups': [group],
  'status': status,
};
Json feed() => {
  'items': [
    {'name': venue, 'slug': 'cancha-central', 'distanceKm': 2.5},
  ],
};

class MemoryVault implements Vault {
  String? value;
  @override
  Future<void> clear() async {
    value = null;
  }

  @override
  Future<String?> read() async => value;
  @override
  Future<void> save(String token) async {
    value = token;
  }
}

class MockBackend {
  final requests = <RequestOptions>[];
  int? error;
  String? failRoute;
  DioExceptionType? network;
  List<Json> memberships = [];
  late final api = Api(
    Dio(BaseOptions(baseUrl: testing.url))
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            if ((failRoute == null || failRoute == options.path) &&
                (network != null || error != null)) {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: network ?? DioExceptionType.badResponse,
                  response: error == null
                      ? null
                      : Response<Object?>(
                          requestOptions: options,
                          statusCode: error,
                        ),
                ),
              );
              return;
            }
            final Object? data = switch (options.path) {
              'auth/login' ||
              'auth/refresh' ||
              'auth/whatsapp/verify' => sessionBody(),
              'auth/providers' => {'password': true, 'google': false},
              'auth/logout' => null,
              'auth/password/forgot' => {'message': 'ok'},
              'auth/whatsapp/code' => {
                'message': 'Si el celular tiene una cuenta activa, enviamos un código por WhatsApp. Vence en 15 minutos.',
              },
              'auth/register' => {
                'message': 'Revisa tu correo para verificar la cuenta.',
              },
              'me/establishments' => memberships,
              'auth/residence-cities' => [
                {
                  'code': '76001',
                  'name': city,
                  'department': 'Valle del Cauca',
                },
              ],
              'public/establishments' || 'me/venues' => feed(),
              'public/establishments/cancha-central' => {
                'name': venue,
                'city': city,
              },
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
      ),
  );
}
