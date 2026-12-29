import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';

typedef CourtQuery = ({String slug, String date, String? spaceId});

String _text(Json value, String key) {
  final field = value[key];
  if (field is! String || field.trim().isEmpty) {
    throw const Failure(Problem.invalidData);
  }
  return field;
}

List<T> _list<T>(Object? value, T Function(Json) parse) {
  if (value is! List) throw const Failure(Problem.invalidData);
  return List.unmodifiable(
    value.map((item) {
      if (item is! Json) throw const Failure(Problem.invalidData);
      return parse(item);
    }),
  );
}

class CourtSlot {
  CourtSlot._(
    this.startsAt,
    this.endsAt,
    this.priceMinor,
    this.currency,
    this.available,
  );
  factory CourtSlot.fromJson(Json value) {
    final start = DateTime.tryParse(_text(value, 'startsAt'));
    final end = DateTime.tryParse(_text(value, 'endsAt'));
    final price = BigInt.tryParse(_text(value, 'priceMinor'));
    final available = value['available'];
    if (start == null ||
        end == null ||
        !end.isAfter(start) ||
        price == null ||
        price.isNegative ||
        available is! bool) {
      throw const Failure(Problem.invalidData);
    }
    return CourtSlot._(start, end, price, _text(value, 'currency'), available);
  }
  final DateTime startsAt, endsAt;
  final BigInt priceMinor;
  final String currency;
  final bool available;
}

class Court {
  Court._(this.id, this.name, this.slug, this.sport, this.image, this.slots);
  factory Court.fromJson(Json value) {
    final image = value['presentationImageUrl'];
    final uri = image is String ? Uri.tryParse(image) : null;
    final sport = value['sport'];
    return Court._(
      _text(value, 'id'),
      _text(value, 'name'),
      _text(value, 'slug'),
      sport is String ? sport : null,
      uri != null &&
              uri.scheme == 'https' &&
              uri.host.isNotEmpty &&
              uri.userInfo.isEmpty
          ? uri
          : null,
      _list(value['slots'], CourtSlot.fromJson),
    );
  }
  final String id, name, slug;
  final String? sport;
  final Uri? image;
  final List<CourtSlot> slots;
}

class CourtAvailability {
  CourtAvailability._(this.query, this.timezone, this.currency, this.courts);
  final CourtQuery query;
  final String timezone, currency;
  final List<Court> courts;
}

class CourtsRepository {
  CourtsRepository(this.api);
  final Api api;
  Future<CourtAvailability> fetch(CourtQuery query) async {
    if (query.slug.trim().isEmpty ||
        query.slug.contains('/') ||
        query.slug.contains('..') ||
        query.spaceId?.trim().isEmpty == true) {
      throw ArgumentError(
        'Selecciona un establecimiento y una cancha válidos.',
      );
    }
    final date = DateTime.tryParse(query.date);
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(query.date) ||
        date == null ||
        date.toIso8601String().substring(0, 10) != query.date) {
      throw ArgumentError('Selecciona una fecha válida.');
    }
    final data = await api.get<Json>(
      'public/establishments/${Uri.encodeComponent(query.slug)}/availability',
      params: {
        'date': query.date,
        if (query.spaceId != null) 'spaceId': query.spaceId,
      },
    );
    if (_text(data, 'date') != query.date) {
      throw const Failure(Problem.invalidData);
    }
    final courts = _list(data['spaces'], Court.fromJson);
    if (query.spaceId != null &&
        courts.any((court) => court.id != query.spaceId)) {
      throw const Failure(Problem.invalidData);
    }
    return CourtAvailability._(
      query,
      _text(data, 'timezone'),
      _text(data, 'currency'),
      courts,
    );
  }
}

String courtErrorMessage(Object? error) =>
    error is Failure && error.status == 404
    ? 'El establecimiento o la cancha ya no está disponible.'
    : errorMessage(error);

final courtsRepositoryProvider = Provider(
  (ref) => CourtsRepository(ref.watch(apiProvider)),
);
final courtAvailabilityProvider = FutureProvider.autoDispose
    .family<CourtAvailability, CourtQuery>(
      (ref, query) => ref.watch(courtsRepositoryProvider).fetch(query),
      retry: (_, _) => null,
    );
