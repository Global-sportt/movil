import 'package:dio/dio.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/content/content_repository.dart';

const newsId = 'news-1';
const newsTitle = 'Torneo de fútbol';
const newsBody = 'Inscripciones abiertas para el torneo de fútbol.';
const newsPublished = '2026-12-01T15:00:00Z';
const newsEnds = '2026-12-31T23:00:00Z';
const eventId = 'event-1';
const eventName = 'Copa Ciudad';
const eventSport = 'Fútbol';
const eventSlug = 'club-norte';
const eventVenueName = 'Club Norte';
const eventCity = 'Cali';
const eventStarts = '2026-12-20T15:00:00Z';
const eventEnds = '2026-12-20T17:00:00Z';

Json newsJson() => {
  'id': newsId,
  'title': newsTitle,
  'body': newsBody,
  'publishedAt': newsPublished,
  'endsAt': newsEnds,
  'establishmentId': null,
};

Json eventJson() => {
  'id': eventId,
  'name': eventName,
  'sport': eventSport,
  'establishment': {
    'id': 'venue-1',
    'name': eventVenueName,
    'slug': eventSlug,
    'city': eventCity,
  },
  'startsAt': eventStarts,
  'endsAt': eventEnds,
  'remainingSlots': 8,
  'registrationOpen': true,
};

Map<String, Object?> defaultRoutes() => {
  'public/news': {
    'items': [
      newsJson(),
      {'id': 'incompleta'},
      'basura',
    ],
    'nextCursor': null,
    'hasMore': false,
  },
  'public/news/$newsId': newsJson(),
  'public/events': {
    'items': [
      eventJson(),
      {'id': 'roto'},
    ],
    'page': 1,
    'pageSize': eventsPageSize,
    'total': 1,
    'totalPages': 1,
  },
  'public/events/$eventId': eventJson(),
};

NewsFeed sampleNewsFeed() => parseNewsFeed(defaultRoutes()['public/news']);

NewsItem sampleNewsItem() => NewsItem.fromJson(newsJson());

EventsFeed sampleEventsFeed() =>
    parseEventsFeed(defaultRoutes()['public/events']);

PublicEvent sampleEvent() => PublicEvent.fromJson(eventJson());

/// Sustituye solo el transporte de Dio para ejercitar el Api real.
class ContentMock {
  ContentMock([Map<String, Object?>? routes])
    : routes = routes ?? defaultRoutes();
  final Map<String, Object?> routes;
  final Set<String> failing = {};
  final requests = <RequestOptions>[];
  late final api = Api(
    Dio(BaseOptions(baseUrl: 'https://example.test/api/v1/'))
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            if (failing.contains(options.path) ||
                !routes.containsKey(options.path)) {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.badResponse,
                  response: Response<Object?>(
                    requestOptions: options,
                    statusCode: failing.contains(options.path) ? 503 : 404,
                  ),
                ),
              );
              return;
            }
            handler.resolve(
              Response<Object?>(
                requestOptions: options,
                data: routes[options.path],
                statusCode: 200,
              ),
            );
          },
        ),
      ),
  );
  late final repository = ContentRepository(api);
}
