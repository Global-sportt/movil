import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';

/// Límites del contrato público: `GET /public/news` acepta hasta 50 por página
/// y `GET /public/events` hasta 48. La sección muestra la primera página.
const newsPageLimit = 50;
const eventsPageSize = 48;

String _text(Json value, String key) {
  final field = value[key];
  if (field is! String || field.trim().isEmpty) {
    throw const Failure(Problem.invalidData);
  }
  return field;
}

String? _optionalText(Object? value) =>
    value is String && value.trim().isNotEmpty ? value : null;

DateTime? _instant(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

class NewsItem {
  NewsItem._({
    required this.id,
    required this.title,
    required this.body,
    required this.publishedAt,
    required this.endsAt,
    required this.establishmentId,
  });

  factory NewsItem.fromJson(Json value) {
    final body = value['body'];
    if (body is! String) throw const Failure(Problem.invalidData);
    final publishedAt = _instant(value['publishedAt']);
    if (publishedAt == null) throw const Failure(Problem.invalidData);
    return NewsItem._(
      id: _text(value, 'id'),
      title: _text(value, 'title'),
      body: body,
      publishedAt: publishedAt,
      endsAt: _instant(value['endsAt']),
      establishmentId: _optionalText(value['establishmentId']),
    );
  }

  final String id;
  final String title;
  final String body;
  final DateTime publishedAt;
  final DateTime? endsAt;
  final String? establishmentId;
}

class NewsFeed {
  const NewsFeed(this.items);
  final List<NewsItem> items;
}

/// Proyección tolerante: una fila sin `id`, `title`, `body` o `publishedAt`
/// válidos se descarta en vez de romper el listado. Acepta `{ items }` o un
/// arreglo suelto, igual que el cliente web.
NewsFeed parseNewsFeed(Object? data) {
  final Object? rawItems;
  if (data is List) {
    rawItems = data;
  } else if (data is Json && data['items'] is List) {
    rawItems = data['items'];
  } else {
    throw const Failure(Problem.invalidData);
  }
  final items = <NewsItem>[];
  for (final raw in rawItems as List<dynamic>) {
    if (raw is! Json) continue;
    try {
      items.add(NewsItem.fromJson(raw));
    } on Failure {
      // Fila imposible de pintar: se omite.
    }
  }
  return NewsFeed(List.unmodifiable(items));
}

class EventVenue {
  EventVenue._(this.id, this.name, this.slug, this.city);

  factory EventVenue.fromJson(Json value) => EventVenue._(
    value['id'] is String ? value['id'] as String : '',
    _text(value, 'name'),
    _text(value, 'slug'),
    _optionalText(value['city']),
  );

  final String id, name, slug;
  final String? city;
}

class PublicEvent {
  PublicEvent._({
    required this.id,
    required this.name,
    required this.sport,
    required this.venue,
    required this.startsAt,
    required this.endsAt,
    required this.remainingSlots,
    required this.registrationOpen,
  });

  factory PublicEvent.fromJson(Json value) {
    final venue = value['establishment'];
    if (venue is! Json) throw const Failure(Problem.invalidData);
    final slots = value['remainingSlots'];
    return PublicEvent._(
      id: _text(value, 'id'),
      name: _text(value, 'name'),
      sport: _text(value, 'sport'),
      venue: EventVenue.fromJson(venue),
      startsAt: _instant(value['startsAt']),
      endsAt: _instant(value['endsAt']),
      remainingSlots: slots is num && slots.isFinite && slots >= 0
          ? slots.floor()
          : null,
      registrationOpen: value['registrationOpen'] == true,
    );
  }

  final String id;
  final String name;
  final String sport;
  final EventVenue venue;
  final DateTime? startsAt;
  final DateTime? endsAt;

  /// Plazas restantes informadas por el servidor; `null` si no las publica.
  final int? remainingSlots;
  final bool registrationOpen;
}

class EventsFeed {
  const EventsFeed(this.items);
  final List<PublicEvent> items;
}

EventsFeed parseEventsFeed(Object? data) {
  if (data is! Json) throw const Failure(Problem.invalidData);
  final rawItems = data['items'];
  if (rawItems is! List) throw const Failure(Problem.invalidData);
  final items = <PublicEvent>[];
  for (final raw in rawItems) {
    if (raw is! Json) continue;
    try {
      items.add(PublicEvent.fromJson(raw));
    } on Failure {
      // Fila sin los datos mínimos: se omite.
    }
  }
  return EventsFeed(List.unmodifiable(items));
}

/// Feed público del Cliente: `GET /public/news` no expone `authorId`.
class ContentRepository {
  ContentRepository(this._api);
  final Api _api;

  Future<NewsFeed> news() async => parseNewsFeed(
    await _api.get<Object?>(
      'public/news',
      params: const {'limit': newsPageLimit},
    ),
  );

  Future<NewsItem> newsItem(String id) async {
    final data = await _api.get<Object?>(
      'public/news/${Uri.encodeComponent(id)}',
    );
    if (data is! Json) throw const Failure(Problem.invalidData);
    return NewsItem.fromJson(data);
  }

  Future<EventsFeed> events() async => parseEventsFeed(
    await _api.get<Object?>(
      'public/events',
      params: const {'page': 1, 'pageSize': eventsPageSize},
    ),
  );

  Future<PublicEvent> event(String id) async {
    final data = await _api.get<Object?>(
      'public/events/${Uri.encodeComponent(id)}',
    );
    if (data is! Json) throw const Failure(Problem.invalidData);
    return PublicEvent.fromJson(data);
  }
}

String contentErrorMessage(Object? error) =>
    error is Failure && error.status == 404
    ? 'Ese contenido ya no está disponible.'
    : errorMessage(error);

final contentRepositoryProvider = Provider(
  (ref) => ContentRepository(ref.watch(apiProvider)),
);

final newsFeedProvider = FutureProvider.autoDispose<NewsFeed>(
  (ref) => ref.watch(contentRepositoryProvider).news(),
  retry: (_, _) => null,
);

final newsItemProvider = FutureProvider.autoDispose.family<NewsItem, String>(
  (ref, id) => ref.watch(contentRepositoryProvider).newsItem(id),
  retry: (_, _) => null,
);

final eventsFeedProvider = FutureProvider.autoDispose<EventsFeed>(
  (ref) => ref.watch(contentRepositoryProvider).events(),
  retry: (_, _) => null,
);

final eventItemProvider = FutureProvider.autoDispose
    .family<PublicEvent, String>(
      (ref, id) => ref.watch(contentRepositoryProvider).event(id),
      retry: (_, _) => null,
    );
