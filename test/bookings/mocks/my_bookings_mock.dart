import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/auth/session_repository.dart';
import 'package:movil/features/auth/session_view_model.dart';

const upcomingId = '11111111-1111-4111-8111-111111111111';
const historyId = '22222222-2222-4222-8222-222222222222';
const detailPath = 'me/bookings/$upcomingId';
const cancelPath = 'me/bookings/$upcomingId/cancel';
const listPath = 'me/bookings';

final fixedNow = DateTime.utc(2027, 1, 4, 12);
const upcomingStarts = '2027-01-05T15:00:00.000Z';
const upcomingEnds = '2027-01-05T16:00:00.000Z';

Json bookingJson({
  String id = upcomingId,
  String publicCode = 'RES-1001',
  String status = 'confirmed',
  String paymentMethod = 'transfer',
  String totalMinor = '45000',
  String currency = 'COP',
  String startsAt = upcomingStarts,
  String endsAt = upcomingEnds,
  bool extensions = true,
  String? spaceName = 'Cancha Norte',
  String? establishmentName = 'Sede Norte',
  String? establishmentSlug,
  String? spaceSlug,
  String? timezone = 'America/Bogota',
  String? paymentStatus = 'paid',
}) => {
  'id': id,
  'publicCode': publicCode,
  'establishmentId': 'est-1',
  'spaceId': 'space-1',
  'playerId': 'user-1',
  'createdByUserId': 'user-1',
  'status': status,
  'paymentMethod': paymentMethod,
  'totalMinor': totalMinor,
  'currency': currency,
  'startsAt': startsAt,
  'endsAt': endsAt,
  'expiresAt': null,
  'createdAt': '2027-01-04T10:00:00.000Z',
  'updatedAt': '2027-01-04T10:00:00.000Z',
  if (extensions)
    'establishment': {
      'id': 'est-1',
      'name': establishmentName,
      'timezone': timezone,
      'slug': ?establishmentSlug,
    },
  if (extensions)
    'space': {'id': 'space-1', 'name': spaceName, 'slug': ?spaceSlug},
  'paymentStatus': ?paymentStatus,
};

Json bookingsPageJson(
  List<Json> items, {
  String? nextCursor,
  bool hasMore = false,
}) => {'items': items, 'nextCursor': nextCursor, 'hasMore': hasMore};

class FakeSession extends SessionViewModel {
  FakeSession(this.role, [this._userId = 'user-1']);
  final Role role;
  String _userId;
  final posts = <({String path, Json body, Map<String, String>? headers})>[];
  final gets = <({String path, Json? params})>[];
  Future<Json> Function(String path, Json body, Map<String, String>? headers)?
  onPost;
  Future<Object?> Function(String path, Json? params)? onGet;

  @override
  Future<Session?> build() async => _session();

  Session _session() => Session(
    _userId,
    'Alex',
    role,
    DateTime.now().add(const Duration(minutes: 15)),
  );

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

Json expiredPendingBookingJson() => {
  ...bookingJson(status: 'pending_payment', paymentMethod: 'card'),
  'expiresAt': fixedNow.toIso8601String(),
};
