import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../auth/session_view_model.dart';

/// Medios de pago disponibles en la app: efectivo, transferencia y tarjeta.
/// La tarjeta crea una reserva pendiente de pago con bloqueo temporal y se
/// completa en el portal web con DaviPay.
enum BookingPaymentMethod { cash, transfer, card }

extension BookingPaymentMethodWire on BookingPaymentMethod {
  String get wire => switch (this) {
    BookingPaymentMethod.cash => 'cash',
    BookingPaymentMethod.transfer => 'transfer',
    BookingPaymentMethod.card => 'card',
  };

  String get label => switch (this) {
    BookingPaymentMethod.cash => 'Efectivo',
    BookingPaymentMethod.transfer => 'Transferencia',
    BookingPaymentMethod.card => 'Tarjeta',
  };
}

String _text(Json value, String key) {
  final field = value[key];
  if (field is! String || field.trim().isEmpty) {
    throw const Failure(Problem.invalidData);
  }
  return field;
}

DateTime _instant(Json value, String key) {
  final parsed = DateTime.tryParse(_text(value, key));
  if (parsed == null) throw const Failure(Problem.invalidData);
  return parsed;
}

class Booking {
  Booking._({
    required this.id,
    required this.publicCode,
    required this.establishmentId,
    required this.spaceId,
    required this.status,
    required this.paymentMethod,
    required this.totalMinor,
    required this.currency,
    required this.startsAt,
    required this.endsAt,
    required this.expiresAt,
    required this.createdAt,
  });

  factory Booking.fromJson(Json value) {
    final totalMinor = BigInt.tryParse(_text(value, 'totalMinor'));
    if (totalMinor == null || totalMinor.isNegative) {
      throw const Failure(Problem.invalidData);
    }
    final expiresAt = value['expiresAt'];
    return Booking._(
      id: _text(value, 'id'),
      publicCode: _text(value, 'publicCode'),
      establishmentId: _text(value, 'establishmentId'),
      spaceId: _text(value, 'spaceId'),
      status: _text(value, 'status'),
      paymentMethod: _text(value, 'paymentMethod'),
      totalMinor: totalMinor,
      currency: _text(value, 'currency'),
      startsAt: _instant(value, 'startsAt'),
      endsAt: _instant(value, 'endsAt'),
      expiresAt: expiresAt is String ? DateTime.tryParse(expiresAt) : null,
      createdAt: switch (value['createdAt']) {
        final String raw => DateTime.tryParse(raw),
        _ => null,
      },
    );
  }

  final String id;
  final String publicCode;
  final String establishmentId;
  final String spaceId;
  final String status;
  final String paymentMethod;
  final BigInt totalMinor;
  final String currency;
  final DateTime startsAt;
  final DateTime endsAt;
  final DateTime? expiresAt;
  final DateTime? createdAt;

  bool get isConfirmed => status == 'confirmed';
  bool get isPendingPayment => status == 'pending_payment';
}

/// `GET /me/bookings/:id/transfer-instructions`: llave congelada al crear la
/// reserva. La API solo la entrega al dueño de una reserva pendiente por
/// transferencia; cualquier otro caso responde error sin exponer la llave.
class BookingTransferInstructions {
  BookingTransferInstructions._({
    required this.bookingId,
    required this.publicCode,
    required this.paymentMethod,
    required this.status,
    required this.totalMinor,
    required this.currency,
    required this.expiresAt,
    required this.transferKey,
  });

  factory BookingTransferInstructions.fromJson(Json value) {
    final totalMinor = BigInt.tryParse(_text(value, 'totalMinor'));
    if (totalMinor == null || totalMinor.isNegative) {
      throw const Failure(Problem.invalidData);
    }
    final expiresAt = value['expiresAt'];
    return BookingTransferInstructions._(
      bookingId: _text(value, 'bookingId'),
      publicCode: _text(value, 'publicCode'),
      paymentMethod: _text(value, 'paymentMethod'),
      status: _text(value, 'status'),
      totalMinor: totalMinor,
      currency: _text(value, 'currency'),
      expiresAt: expiresAt is String ? DateTime.tryParse(expiresAt) : null,
      transferKey: _text(value, 'transferKey'),
    );
  }

  final String bookingId;
  final String publicCode;
  final String paymentMethod;
  final String status;
  final BigInt totalMinor;
  final String currency;
  final DateTime? expiresAt;
  final String transferKey;
}

/// Clave de idempotencia por intento de reserva: UUID v4 aleatorio.
String newIdempotencyKey([Random? source]) {
  final random = source ?? Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int from, int to) => bytes
      .sublist(from, to)
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}

String bookingErrorMessage(Object? error) {
  if (error is Failure) {
    if (error.code == 'SLOT_TAKEN') {
      return 'Esa franja ya no está disponible. Elige otro horario.';
    }
    if (error.code == 'IDEMPOTENCY_KEY_REUSED') {
      return 'Ya registramos un intento con estos datos. Revisa tus reservas antes de intentar de nuevo.';
    }
    if (error.code == 'SPACE_NOT_FOUND') {
      return 'La cancha ya no está disponible.';
    }
    if (error.status == 409) {
      return 'La reserva no se pudo completar por un conflicto de horario.';
    }
  }
  return errorMessage(error);
}

class BookingRepository {
  BookingRepository(this._session);
  final SessionViewModel _session;

  /// `POST /bookings`: crea una reserva propia con los límites exactos de la
  /// franja y la clave de idempotencia del intento.
  Future<Booking> create({
    required String spaceId,
    required DateTime startsAt,
    required DateTime endsAt,
    required BookingPaymentMethod method,
    required String idempotencyKey,
  }) async {
    final data = await _session.post<Json>(
      'bookings',
      {
        'spaceId': spaceId,
        'startsAt': startsAt.toUtc().toIso8601String(),
        'endsAt': endsAt.toUtc().toIso8601String(),
        'paymentMethod': method.wire,
      },
      headers: {'Idempotency-Key': idempotencyKey},
    );
    return Booking.fromJson(data);
  }

  /// Busca en `GET /me/bookings` el resultado de un intento anterior con los
  /// mismos datos; se usa tras un 409 `IDEMPOTENCY_KEY_REUSED`, un fallo de
  /// transporte o una respuesta ilegible.
  ///
  /// La lista viene paginada (`limit`, `cursor`, `hasMore`, `nextCursor`): un
  /// vacío en la primera página no prueba que la reserva no exista, así que se
  /// recorre `nextCursor` hasta encontrar una coincidencia o agotar las
  /// páginas. `null` es definitivo solo al terminar; si una página falla o la
  /// paginación no avanza, el `Failure` sube para que el llamador conserve el
  /// intento y su clave.
  Future<Booking?> findAttempt({
    required String spaceId,
    required DateTime startsAt,
    required DateTime endsAt,
    required BookingPaymentMethod method,
  }) async {
    const recoverable = {'pending_payment', 'confirmed', 'checked_in'};
    final seenCursors = <String>{};
    String? cursor;

    while (true) {
      final data = await _session.get<Object?>(
        'me/bookings',
        params: {'limit': 20, 'cursor': ?cursor},
      );
      final page = _bookingPage(data);
      Booking? match;
      for (final raw in page.items) {
        if (raw is! Json) continue;
        try {
          final booking = Booking.fromJson(raw);
          if (!recoverable.contains(booking.status) ||
              booking.spaceId != spaceId ||
              booking.paymentMethod != method.wire ||
              !booking.startsAt.isAtSameMomentAs(startsAt) ||
              !booking.endsAt.isAtSameMomentAs(endsAt)) {
            continue;
          }
          if (match == null || _isNewer(booking, match)) match = booking;
        } on Failure {
          // Fila incompleta de la lista: se omite.
        }
      }
      if (match != null) return match;
      if (!page.hasMore) return null;

      final next = page.nextCursor;
      if (next == null || !seenCursors.add(next)) {
        // `hasMore` sin cursor nuevo: no se puede seguir buscando y dar `null`
        // haría creer que la reserva no existe.
        throw const Failure(Problem.invalidData);
      }
      cursor = next;
    }
  }

  /// `GET /me/bookings/:id/transfer-instructions`: solo devuelve la llave de
  /// una reserva propia pendiente por transferencia.
  Future<BookingTransferInstructions> transferInstructions(
    String bookingId,
  ) async {
    final id = bookingId.trim();
    if (id.isEmpty) throw const Failure(Problem.invalidData);
    final data = await _session.get<Object?>(
      'me/bookings/${Uri.encodeComponent(id)}/transfer-instructions',
    );
    if (data is! Json) throw const Failure(Problem.invalidData);
    return BookingTransferInstructions.fromJson(data);
  }

  ({List<dynamic> items, bool hasMore, String? nextCursor}) _bookingPage(
    Object? data,
  ) {
    switch (data) {
      case List<dynamic>():
        // Respuesta legacy sin paginación: se agota en una sola página.
        return (items: data, hasMore: false, nextCursor: null);
      case Json():
        final items = data['items'];
        // En una respuesta paginada `hasMore` decide si la búsqueda terminó:
        // ausente o de otro tipo no puede leerse como `false`, porque un vacío
        // en esa página daría la reserva por inexistente y descartaría la clave.
        final hasMore = data['hasMore'];
        if (items is! List || hasMore is! bool) {
          throw const Failure(Problem.invalidData);
        }
        final next = data['nextCursor'];
        return (
          items: items,
          hasMore: hasMore,
          nextCursor: next is String && next.isNotEmpty ? next : null,
        );
      default:
        throw const Failure(Problem.invalidData);
    }
  }

  bool _isNewer(Booking candidate, Booking current) {
    final a = candidate.createdAt;
    final b = current.createdAt;
    if (a == null) return false;
    if (b == null) return true;
    return a.isAfter(b);
  }
}

final bookingRepositoryProvider = Provider((ref) {
  // La sesión autenticada forma parte de la identidad del repositorio: al
  // cambiar de usuario se descartan las consultas en curso del anterior.
  ref.watch(sessionProvider.select((state) => state.value?.id));
  return BookingRepository(ref.watch(sessionProvider.notifier));
});

final bookingTransferInstructionsProvider = FutureProvider.autoDispose
    .family<BookingTransferInstructions, String>(
      (ref, bookingId) =>
          ref.watch(bookingRepositoryProvider).transferInstructions(bookingId),
      retry: (_, _) => null,
    );
