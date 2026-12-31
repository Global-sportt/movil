import 'package:flutter_test/flutter_test.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/content/content_format.dart';
import 'package:movil/features/content/content_repository.dart';
import 'package:movil/features/content/event_detail_page.dart';

import 'mocks/content_mock.dart';

void main() {
  group('noticias', () {
    test('carga el feed público con el límite del contrato', () async {
      final mock = ContentMock();
      final feed = await mock.repository.news();

      expect(feed.items, hasLength(1));
      final item = feed.items.single;
      expect(item.id, newsId);
      expect(item.title, newsTitle);
      expect(item.body, newsBody);
      expect(item.publishedAt.toUtc(), DateTime.parse(newsPublished));
      expect(item.endsAt?.toUtc(), DateTime.parse(newsEnds));
      expect(item.establishmentId, isNull);
      expect(mock.requests.single.path, 'public/news');
      expect(mock.requests.single.queryParameters, {'limit': newsPageLimit});
    });

    test('acepta un arreglo suelto y descarta filas incompletas', () {
      final feed = parseNewsFeed([
        newsJson(),
        {'id': 'sin-cuerpo', 'title': 'x', 'publishedAt': newsPublished},
        {'title': 'sin-id', 'body': 'x', 'publishedAt': newsPublished},
      ]);
      expect(feed.items.single.id, newsId);
    });

    test('rechaza un feed sin listado de items', () {
      expect(
        () => parseNewsFeed({'items': 'no-es-lista'}),
        throwsA(isA<Failure>()),
      );
      expect(() => parseNewsFeed('texto'), throwsA(isA<Failure>()));
    });

    test('carga el detalle de una noticia por su id', () async {
      final mock = ContentMock();
      final item = await mock.repository.newsItem(newsId);

      expect(item.title, newsTitle);
      expect(mock.requests.single.path, 'public/news/$newsId');
    });

    test('rechaza un detalle sin título', () async {
      final mock = ContentMock({
        ...defaultRoutes(),
        'public/news/mala': {
          'id': 'mala',
          'body': 'x',
          'publishedAt': newsPublished,
        },
      });
      await expectLater(
        mock.repository.newsItem('mala'),
        throwsA(isA<Failure>()),
      );
    });
  });

  group('eventos', () {
    test('carga la primera página de eventos publicados', () async {
      final mock = ContentMock();
      final feed = await mock.repository.events();

      expect(feed.items, hasLength(1));
      final event = feed.items.single;
      expect(event.id, eventId);
      expect(event.name, eventName);
      expect(event.sport, eventSport);
      expect(event.venue.name, eventVenueName);
      expect(event.venue.slug, eventSlug);
      expect(event.venue.city, eventCity);
      expect(event.startsAt?.toUtc(), DateTime.parse(eventStarts));
      expect(event.endsAt?.toUtc(), DateTime.parse(eventEnds));
      expect(event.remainingSlots, 8);
      expect(event.registrationOpen, isTrue);
      expect(mock.requests.single.path, 'public/events');
      expect(mock.requests.single.queryParameters, {
        'page': 1,
        'pageSize': eventsPageSize,
      });
    });

    test('tolera eventos sin plazas, sin fechas y con ciudad nula', () {
      final feed = parseEventsFeed({
        'items': [
          {
            ...eventJson(),
            'remainingSlots': null,
            'startsAt': 'no-es-fecha',
            'endsAt': null,
            'establishment': {
              'id': 'venue-1',
              'name': eventVenueName,
              'slug': eventSlug,
              'city': null,
            },
          },
        ],
      });
      final event = feed.items.single;
      expect(event.remainingSlots, isNull);
      expect(event.startsAt, isNull);
      expect(event.endsAt, isNull);
      expect(event.venue.city, isNull);
    });

    test('rechaza un listado de eventos inválido', () {
      expect(() => parseEventsFeed({'items': null}), throwsA(isA<Failure>()));
      expect(() => parseEventsFeed(<Object?>[]), throwsA(isA<Failure>()));
    });

    test('carga el detalle de un evento por su id', () async {
      final mock = ContentMock();
      final event = await mock.repository.event(eventId);

      expect(event.name, eventName);
      expect(mock.requests.single.path, 'public/events/$eventId');
    });

    test('rechaza un evento sin sede', () async {
      final mock = ContentMock({
        ...defaultRoutes(),
        'public/events/malo': {'id': 'malo', 'name': 'X', 'sport': 'Fútbol'},
      });
      await expectLater(mock.repository.event('malo'), throwsA(isA<Failure>()));
    });
  });

  test('un 404 se traduce en contenido no disponible', () async {
    final mock = ContentMock();
    await expectLater(
      mock.repository.newsItem('desaparecida'),
      throwsA(
        isA<Failure>().having((failure) => failure.status, 'status', 404),
      ),
    );
    expect(
      contentErrorMessage(const Failure(Problem.http, 404)),
      'Ese contenido ya no está disponible.',
    );
    expect(
      contentErrorMessage(const Failure(Problem.timeout)),
      const Failure(Problem.timeout).message,
    );
  });

  group('etiquetas', () {
    test('fecha y hora locales del contenido', () {
      final date = DateTime(2026, 12, 5, 15, 30);
      expect(contentDateLabel(date), 'sáb 5 dic 2026');
      expect(contentTimeLabel(date), '15:30');
      expect(
        contentDateLabel(DateTime.utc(2026, 12, 1, 2)),
        contentDateLabel(DateTime.utc(2026, 12, 1, 2).toLocal()),
      );
    });

    test('evento con fechas, sin fechas y sin plazas', () {
      final event = sampleEvent();
      final start = DateTime.parse(eventStarts);
      final end = DateTime.parse(eventEnds);
      final sameLocalDay = contentDateLabel(start) == contentDateLabel(end);
      expect(
        eventDateLabel(event),
        sameLocalDay
            ? '${contentDateLabel(start)} · '
                  '${contentTimeLabel(start)} – ${contentTimeLabel(end)}'
            : '${contentDateLabel(start)} · '
                  '${contentTimeLabel(start)} – '
                  '${contentDateLabel(end)} · ${contentTimeLabel(end)}',
      );
      expect(eventVenueLabel(event.venue), '$eventVenueName · $eventCity');

      // Fechas locales explícitas: la expectativa no depende de la zona del
      // equipo que ejecuta la prueba.
      PublicEvent localEvent(DateTime localStart, DateTime localEnd) =>
          parseEventsFeed({
            'items': [
              {
                ...eventJson(),
                'startsAt': localStart.toUtc().toIso8601String(),
                'endsAt': localEnd.toUtc().toIso8601String(),
              },
            ],
          }).items.single;
      expect(
        eventDateLabel(
          localEvent(DateTime(2026, 12, 20, 15), DateTime(2026, 12, 20, 17)),
        ),
        'dom 20 dic 2026 · 15:00 – 17:00',
      );
      expect(
        eventDateLabel(
          localEvent(DateTime(2026, 12, 20, 23), DateTime(2026, 12, 21, 1)),
        ),
        'dom 20 dic 2026 · 23:00 – lun 21 dic 2026 · 01:00',
      );

      final incomplete = parseEventsFeed({
        'items': [
          {
            ...eventJson(),
            'startsAt': null,
            'endsAt': null,
            'remainingSlots': null,
            'establishment': {
              'id': 'venue-1',
              'name': eventVenueName,
              'slug': eventSlug,
              'city': null,
            },
          },
        ],
      }).items.single;
      expect(eventDateLabel(incomplete), 'Fecha por confirmar');
      expect(eventVenueLabel(incomplete.venue), eventVenueName);
      expect(eventSlotsLabel(incomplete.remainingSlots), '');
      expect(eventSlotsLabel(0), 'Sin cupos disponibles');
      expect(eventSlotsLabel(1), '1 cupo disponible');
      expect(eventSlotsLabel(8), '8 cupos disponibles');
    });
  });
}
