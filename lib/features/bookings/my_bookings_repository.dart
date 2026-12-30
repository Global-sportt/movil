import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../auth/session_view_model.dart';

String _requiredText(Json value, String key) {
  final field = value[key];
  if (field is! String || field.trim().isEmpty) {
    throw const Failure(Problem.invalidData);
  }
  return field;
}

DateTime _requiredInstant(Json value, String key) {
  final parsed = DateTime.tryParse(_requiredText(value, key));
  if (parsed == null) throw const Failure(Problem.invalidData);
  return parsed;
}

String? _optionalText(Json value, String key) {
  final field = value[key];
  return field is String && field.trim().isNotEmpty ? field : null;
}

/// Reserva propia tal como la devuelven `GET /me/bookings` y
/// `GET /me/bookings/:id`. Las extensiones (`establishment`, `space`,
/// `paymentStatus`) son opcionales hasta el rollout del contrato.
class MyBooking {
  MyBooking._({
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
    required this.establishmentName,
    required this.establishmentTimezone,
    required this.spaceName,
    required this.paymentStatus,
  });

  factory MyBooking.fromJson(Json value) {
    final totalMinor = BigInt.tryParse(_requiredText(value, 'totalMinor'));
    if (totalMinor == null || totalMinor.isNegative) {
      throw const Failure(Problem.invalidData);
    }
    final establishment = value['establishment'];
    final space = value['space'];
    final paymentStatus = value['paymentStatus'];
    final expiresAt = value['expiresAt'];
    return MyBooking._(
      id: _requiredText(value, 'id'),
      publicCode: _requiredText(value, 'publicCode'),
      establishmentId: _requiredText(value, 'establishmentId'),
      spaceId: _requiredText(value, 'spaceId'),
      status: _requiredText(value, 'status'),
      paymentMethod: _requiredText(value, 'paymentMethod'),
      totalMinor: totalMinor,
      currency: _requiredText(value, 'currency'),
      startsAt: _requiredInstant(value, 'startsAt'),
      endsAt: _requiredInstant(value, 'endsAt'),
      expiresAt: expiresAt is String ? DateTime.tryParse(expiresAt) : null,
      establishmentName: establishment is Json
          ? _optionalText(establishment, 'name')
          : null,
      establishmentTimezone: establishment is Json
          ? _optionalText(establishment, 'timezone')
          : null,
      spaceName: space is Json ? _optionalText(space, 'name') : null,
      paymentStatus: paymentStatus is String && paymentStatus.trim().isNotEmpty
          ? paymentStatus
          : null,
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
  final String? establishmentName;
  final String? establishmentTimezone;
  final String? spaceName;
  final String? paymentStatus;
}

class MyBookingsResult {
  const MyBookingsResult({
    required this.items,
    required this.nextCursor,
    required this.hasMore,
  });

  final List<MyBooking> items;
  final String? nextCursor;
  final bool hasMore;
}

class MyBookingsRepository {
  MyBookingsRepository(this._session);
  final SessionViewModel _session;

  /// `GET /me/bookings` paginado por cursor. Acepta también la lista legacy
  /// (array) mientras la API termina el despliegue.
  Future<MyBookingsResult> list({int limit = 20, String? cursor}) async {
    final data = await _session.get<Object?>(
      'me/bookings',
      params: {
        'limit': limit,
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    return _normalize(data);
  }

  Future<MyBooking> detail(String id) async {
    final data = await _session.get<Object?>(
      'me/bookings/${Uri.encodeComponent(id)}',
    );
    return _booking(data);
  }

  Future<MyBooking> cancel(String id) async {
    final data = await _session.post<Object?>(
      'me/bookings/${Uri.encodeComponent(id)}/cancel',
      const <String, Object?>{},
    );
    return _booking(data);
  }

  MyBooking _booking(Object? data) {
    if (data is! Json) throw const Failure(Problem.invalidData);
    return MyBooking.fromJson(data);
  }

  MyBookingsResult _normalize(Object? data) {
    if (data is List<dynamic>) {
      return MyBookingsResult(
        items: _items(data),
        nextCursor: null,
        hasMore: false,
      );
    }
    if (data is Json && data['items'] is List<dynamic>) {
      final rawCursor = data['nextCursor'];
      final nextCursor = rawCursor is String && rawCursor.isNotEmpty
          ? rawCursor
          : null;
      return MyBookingsResult(
        items: _items(data['items'] as List<dynamic>),
        nextCursor: nextCursor,
        hasMore: data['hasMore'] == true && nextCursor != null,
      );
    }
    throw const Failure(Problem.invalidData);
  }

  List<MyBooking> _items(List<dynamic> raw) => List.unmodifiable([
    for (final item in raw)
      if (item is Json)
        MyBooking.fromJson(item)
      else
        throw const Failure(Problem.invalidData),
  ]);
}

final myBookingsRepositoryProvider = Provider(
  (ref) => MyBookingsRepository(ref.watch(sessionProvider.notifier)),
);

const _keepLoadMoreError = Object();

class MyBookingsState {
  const MyBookingsState({
    required this.items,
    required this.nextCursor,
    required this.hasMore,
    this.loadingMore = false,
    this.loadMoreError,
  });

  final List<MyBooking> items;
  final String? nextCursor;
  final bool hasMore;
  final bool loadingMore;
  final Object? loadMoreError;

  MyBookingsState copyWith({
    bool? loadingMore,
    Object? loadMoreError = _keepLoadMoreError,
  }) => MyBookingsState(
    items: items,
    nextCursor: nextCursor,
    hasMore: hasMore,
    loadingMore: loadingMore ?? this.loadingMore,
    loadMoreError: identical(loadMoreError, _keepLoadMoreError)
        ? this.loadMoreError
        : loadMoreError,
  );
}

final myBookingsProvider =
    AsyncNotifierProvider.autoDispose<MyBookingsViewModel, MyBookingsState>(
      MyBookingsViewModel.new,
      retry: (_, _) => null,
    );

class MyBookingsViewModel extends AsyncNotifier<MyBookingsState> {
  static const pageSize = 20;

  @override
  Future<MyBookingsState> build() async {
    final result = await ref
        .watch(myBookingsRepositoryProvider)
        .list(limit: pageSize);
    return MyBookingsState(
      items: result.items,
      nextCursor: result.nextCursor,
      hasMore: result.hasMore,
    );
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final result = await ref
          .read(myBookingsRepositoryProvider)
          .list(limit: pageSize);
      return MyBookingsState(
        items: result.items,
        nextCursor: result.nextCursor,
        hasMore: result.hasMore,
      );
    });
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null ||
        current.loadingMore ||
        !current.hasMore ||
        current.nextCursor == null) {
      return;
    }
    state = AsyncData(current.copyWith(loadingMore: true, loadMoreError: null));
    try {
      final result = await ref
          .read(myBookingsRepositoryProvider)
          .list(limit: pageSize, cursor: current.nextCursor);
      if (!ref.mounted) return;
      final seen = {for (final booking in current.items) booking.id};
      state = AsyncData(
        MyBookingsState(
          items: List.unmodifiable([
            ...current.items,
            ...result.items.where((booking) => seen.add(booking.id)),
          ]),
          nextCursor: result.nextCursor,
          hasMore: result.hasMore,
        ),
      );
    } on Object catch (error) {
      if (!ref.mounted) return;
      state = AsyncData(
        current.copyWith(loadingMore: false, loadMoreError: error),
      );
    }
  }
}

final myBookingDetailProvider = FutureProvider.autoDispose
    .family<MyBooking, String>(
      (ref, id) => ref.watch(myBookingsRepositoryProvider).detail(id),
      retry: (_, _) => null,
    );
