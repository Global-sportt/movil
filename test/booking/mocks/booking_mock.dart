import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/auth/session_repository.dart';
import 'package:movil/features/auth/session_view_model.dart';

const bookingSlug = 'sede-prueba';
const bookingSpaceId = 'cancha-prueba';
const bookingSpaceName = 'Cancha principal';
const bookingVenueName = 'Cancha Central';
const bookingTimezone = 'America/Bogota';
const todayDate = '2027-01-04';
const nextDate = '2027-01-05';
final fixedNow = DateTime(2027, 1, 4, 9);

String slotInstant(String date, int hour) =>
    '${date}T${hour.toString().padLeft(2, '0')}:00:00.000Z';

Json slotJson(
  String date, {
  int hour = 15,
  bool available = true,
  String priceMinor = '45000',
  String currency = 'COP',
}) => {
  'startsAt': slotInstant(date, hour),
  'endsAt': slotInstant(date, hour + 1),
  'priceMinor': priceMinor,
  'currency': currency,
  'available': available,
};

Json dayJson(String date, {List<Json>? slots}) => {
  'date': date,
  'timezone': bookingTimezone,
  'currency': 'COP',
  'spaces': [
    {
      'id': bookingSpaceId,
      'name': bookingSpaceName,
      'slug': 'principal',
      'sport': 'Fútbol',
      'presentationImageUrl': null,
      'slots': slots ?? [slotJson(date)],
    },
  ],
};

Json bookingJson({
  String id = 'booking-1',
  String publicCode = 'RES-0001',
  String status = 'confirmed',
  String paymentMethod = 'cash',
  String totalMinor = '45000',
  String startsAt = '2027-01-04T15:00:00.000Z',
  String endsAt = '2027-01-04T16:00:00.000Z',
  String? expiresAt,
  String createdAt = '2027-01-04T10:00:00.000Z',
}) => {
  'id': id,
  'publicCode': publicCode,
  'establishmentId': 'est-1',
  'spaceId': bookingSpaceId,
  'playerId': 'player-1',
  'createdByUserId': 'user-1',
  'status': status,
  'paymentMethod': paymentMethod,
  'totalMinor': totalMinor,
  'currency': 'COP',
  'startsAt': startsAt,
  'endsAt': endsAt,
  'expiresAt': expiresAt,
  'createdAt': createdAt,
  'updatedAt': createdAt,
};

class BookingApiMock {
  final dayResponses = <String, Future<Json> Function()>{};
  final failingDays = <String>{};
  final requests = <RequestOptions>[];

  late final api = Api(
    Dio(BaseOptions(baseUrl: 'https://example.test/api/v1/'))
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            requests.add(options);
            if (options.path == 'public/establishments/$bookingSlug') {
              handler.resolve(
                Response<Object?>(
                  requestOptions: options,
                  statusCode: 200,
                  data: {'name': bookingVenueName, 'city': 'Cali'},
                ),
              );
              return;
            }
            if (options.path.endsWith('/availability')) {
              final date = options.queryParameters['date'] as String? ?? '';
              if (failingDays.contains(date)) {
                handler.reject(
                  DioException(
                    requestOptions: options,
                    type: DioExceptionType.connectionError,
                  ),
                );
                return;
              }
              final responder = dayResponses[date];
              final data = responder != null
                  ? await responder()
                  : dayJson(date);
              handler.resolve(
                Response<Object?>(
                  requestOptions: options,
                  statusCode: 200,
                  data: data,
                ),
              );
              return;
            }
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.badResponse,
                response: Response<Object?>(
                  requestOptions: options,
                  statusCode: 404,
                  data: {'code': 'NOT_FOUND'},
                ),
              ),
            );
          },
        ),
      ),
  );

  List<RequestOptions> availabilityRequests() => [
    for (final request in requests)
      if (request.path.endsWith('/availability')) request,
  ];
}

class FakeSession extends SessionViewModel {
  FakeSession(this.role, [this._userId = 'user-1']);
  final Role role;
  String _userId;
  final posts = <({String path, Json body, Map<String, String>? headers})>[];
  final gets = <({String path, Json? params})>[];
  Future<Json> Function(String path, Json body, Map<String, String>? headers)?
  onPost;
  Future<Object?> Function(String path, Json? params)? onGet;

  Session _session() => Session(
    _userId,
    'Alex',
    role,
    DateTime.now().add(const Duration(minutes: 15)),
  );

  @override
  Future<Session?> build() async => _session();

  /// Cambia la identidad de la sesión como haría un cierre y nuevo ingreso.
  void switchUser(String userId) {
    _userId = userId;
    state = AsyncData(_session());
  }

  @override
  Future<T> post<T>(
    String path,
    Json body, {
    Map<String, String>? headers,
  }) async {
    posts.add((path: path, body: body, headers: headers));
    final handler = onPost;
    if (handler == null) throw StateError('POST no simulado: $path');
    return (await handler(path, body, headers)) as T;
  }

  @override
  Future<T> get<T>(String path, {Json? params}) async {
    gets.add((path: path, params: params));
    final handler = onGet;
    if (handler == null) throw StateError('GET no simulado: $path');
    return (await handler(path, params)) as T;
  }
}
