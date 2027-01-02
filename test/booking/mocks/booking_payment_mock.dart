import 'package:movil/core/api.dart';

const paymentBookingId = '11111111-1111-4111-8111-111111111111';
const paymentDetailPath = 'me/bookings/$paymentBookingId';
const paymentInstructionsPath =
    'me/bookings/$paymentBookingId/transfer-instructions';
final paymentNow = DateTime.utc(2027, 1, 4, 12);

Json paymentBookingJson({
  String id = paymentBookingId,
  String publicCode = 'RES-2001',
  String status = 'pending_payment',
  String paymentMethod = 'card',
  String? expiresAt = '2027-01-04T12:08:00.000Z',
  String? paymentStatus,
  String? spaceSlug,
  String? establishmentSlug = 'sede-norte',
  String? timezone = 'America/Bogota',
}) => {
  'id': id,
  'publicCode': publicCode,
  'establishmentId': 'est-1',
  'spaceId': 'space-1',
  'playerId': 'user-1',
  'createdByUserId': 'user-1',
  'status': status,
  'paymentMethod': paymentMethod,
  'totalMinor': '45000',
  'currency': 'COP',
  'startsAt': '2027-01-05T15:00:00.000Z',
  'endsAt': '2027-01-05T16:00:00.000Z',
  'expiresAt': expiresAt,
  'createdAt': '2027-01-04T10:00:00.000Z',
  'updatedAt': '2027-01-04T10:00:00.000Z',
  'establishment': {
    'id': 'est-1',
    'name': 'Sede Norte',
    'timezone': ?timezone,
    'slug': ?establishmentSlug,
  },
  'space': {'id': 'space-1', 'name': 'Cancha Norte', 'slug': ?spaceSlug},
  'paymentStatus': ?paymentStatus,
};

Json transferInstructionsJson({
  String transferKey = 'llave-fria-1234',
  String status = 'confirmed',
}) => {
  'bookingId': paymentBookingId,
  'publicCode': 'RES-2001',
  'paymentMethod': 'transfer',
  'status': status,
  'totalMinor': '45000',
  'currency': 'COP',
  'expiresAt': null,
  'transferKey': transferKey,
};

class PaymentBackend {
  PaymentBackend(this.detail);

  Json detail;
  final detailQueue = <Json>[];
  Json? instructions;
  Object? detailError;
  Object? instructionsError;
  final paths = <String>[];

  Future<Object?> onGet(String path, Json? params) async {
    paths.add(path);
    if (path == paymentDetailPath) {
      if (detailError != null) {
        final error = detailError!;
        detailError = null;
        throw error;
      }
      if (detailQueue.isNotEmpty) return detailQueue.removeAt(0);
      return detail;
    }
    if (path == paymentInstructionsPath) {
      if (instructionsError != null) throw instructionsError!;
      return instructions!;
    }
    throw StateError('GET no simulado: $path');
  }
}
