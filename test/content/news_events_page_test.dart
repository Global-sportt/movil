import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/auth/session_repository.dart';
import 'package:movil/features/auth/session_view_model.dart';
import 'package:movil/features/content/content_page.dart';
import 'package:movil/features/content/content_repository.dart';
import 'package:movil/features/content/event_detail_page.dart';
import 'package:movil/features/content/news_detail_page.dart';
import 'package:movil/features/discovery/home_page.dart';

import '../auth/mocks/session_mock.dart' as auth;
import 'mocks/content_mock.dart';

class _FakeSession extends SessionViewModel {
  _FakeSession(this.session);
  final Session? session;

  @override
  Future<Session?> build() async => session;
}

/// Monta la sección con las listas simuladas; cada prueba puede cambiar el
/// resultado de noticias o eventos sin tocar la red.
Widget _page({
  Future<NewsFeed> Function()? news,
  Future<EventsFeed> Function()? events,
}) => ProviderScope(
  overrides: [
    newsFeedProvider.overrideWith(
      (ref) => news == null ? Future.value(sampleNewsFeed()) : news(),
    ),
    eventsFeedProvider.overrideWith(
      (ref) => events == null ? Future.value(sampleEventsFeed()) : events(),
    ),
    newsItemProvider(newsId).overrideWith((ref) async => sampleNewsItem()),
    eventItemProvider(eventId).overrideWith((ref) async => sampleEvent()),
  ],
  child: const MaterialApp(home: NewsEventsPage()),
);

void main() {
  testWidgets('muestra Noticias por defecto y abre el detalle', (tester) async {
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();

    expect(find.text('Noticias'), findsOneWidget);
    expect(find.text('Eventos'), findsOneWidget);
    expect(find.text(newsTitle), findsOneWidget);
    expect(find.text(newsBody), findsNothing);

    await tester.tap(find.text(newsTitle));
    await tester.pumpAndSettle();

    expect(find.text('Noticia'), findsOneWidget);
    expect(find.text(newsBody), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(NewsDetailPage),
        matching: find.byTooltip('Volver'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(newsBody), findsNothing);
    expect(find.text(newsTitle), findsOneWidget);
  });

  testWidgets('cambia a Eventos y lista nombre, fecha, deporte y sede', (
    tester,
  ) async {
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Eventos'));
    await tester.pumpAndSettle();

    expect(find.text(eventName), findsOneWidget);
    expect(find.text(eventDateLabel(sampleEvent())), findsOneWidget);
    expect(find.text(eventSport), findsOneWidget);
    expect(find.text('$eventVenueName · $eventCity'), findsOneWidget);
    expect(find.text('8 cupos disponibles'), findsOneWidget);
  });

  testWidgets('abre el detalle del evento y vuelve a la sección', (
    tester,
  ) async {
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eventos'));
    await tester.pumpAndSettle();

    await tester.tap(find.text(eventName));
    await tester.pumpAndSettle();

    expect(find.text('Evento'), findsOneWidget);
    expect(find.text('Deporte'), findsOneWidget);
    expect(find.text(eventSport), findsOneWidget);
    expect(find.text('$eventVenueName · $eventCity'), findsOneWidget);
    expect(find.text('Inscripciones cerradas.'), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byType(EventDetailPage),
        matching: find.byTooltip('Volver'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(eventName), findsOneWidget);
    expect(find.text('Noticias'), findsOneWidget);
  });

  testWidgets('muestra lista vacía en ambas pestañas', (tester) async {
    await tester.pumpWidget(
      _page(
        news: () async => const NewsFeed([]),
        events: () async => const EventsFeed([]),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Todavía no hay noticias publicadas.'), findsOneWidget);

    await tester.tap(find.text('Eventos'));
    await tester.pumpAndSettle();
    expect(find.text('Todavía no hay eventos publicados.'), findsOneWidget);
  });

  testWidgets('reintenta la carga de noticias tras un error', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      _page(
        news: () async {
          if (attempts++ == 0) throw const Failure(Problem.connection);
          return sampleNewsFeed();
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(const Failure(Problem.connection).message),
      findsOneWidget,
    );
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text(newsTitle), findsOneWidget);
  });

  testWidgets('reintenta la carga de eventos tras un error', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      _page(
        events: () async {
          if (attempts++ == 0) throw const Failure(Problem.timeout);
          return sampleEventsFeed();
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eventos'));
    await tester.pumpAndSettle();

    expect(find.text(const Failure(Problem.timeout).message), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text(eventName), findsOneWidget);
  });

  testWidgets('reintenta el detalle de la noticia', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          newsItemProvider(newsId).overrideWith((ref) async {
            if (attempts++ == 0) throw const Failure(Problem.connection);
            return sampleNewsItem();
          }),
        ],
        child: const MaterialApp(home: NewsDetailPage(newsId: newsId)),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(const Failure(Problem.connection).message),
      findsOneWidget,
    );
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text(newsTitle), findsOneWidget);
    expect(find.text(newsBody), findsOneWidget);
  });

  testWidgets('el detalle del evento cerrado avisa y no ofrece cupos', (
    tester,
  ) async {
    final closed = parseEventsFeed({
      'items': [
        {...eventJson(), 'remainingSlots': 0, 'registrationOpen': false},
      ],
    }).items.single;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          eventItemProvider(eventId).overrideWith((ref) async => closed),
        ],
        child: const MaterialApp(home: EventDetailPage(eventId: eventId)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(eventName), findsOneWidget);
    expect(find.text('Sin cupos disponibles'), findsOneWidget);
    expect(find.text('Inscripciones cerradas.'), findsOneWidget);
  });

  testWidgets('el Cliente entra a Noticias y eventos desde el Inicio', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(
            () => _FakeSession(auth.session(Role.customer)),
          ),
          newsFeedProvider.overrideWith((ref) async => sampleNewsFeed()),
          eventsFeedProvider.overrideWith((ref) async => sampleEventsFeed()),
          newsItemProvider(newsId)
              .overrideWith((ref) async => sampleNewsItem()),
          eventItemProvider(eventId).overrideWith((ref) async => sampleEvent()),
        ],
        child: const MaterialApp(home: HomePage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Noticias y eventos'), findsOneWidget);
    await tester.tap(find.text('Noticias y eventos'));
    await tester.pumpAndSettle();

    expect(find.text('Noticias'), findsOneWidget);
    expect(find.text('Eventos'), findsOneWidget);
    expect(find.text(newsTitle), findsOneWidget);
  });

  testWidgets('el acceso de gestión no muestra Noticias y eventos', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(
            () => _FakeSession(auth.session(Role.staff)),
          ),
        ],
        child: const MaterialApp(home: HomePage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Noticias y eventos'), findsNothing);
    expect(find.text('Acceso de administrador'), findsOneWidget);
  });
}
