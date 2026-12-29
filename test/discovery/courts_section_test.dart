import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/discovery/courts_section.dart';
import 'package:movil/features/discovery/venue_page.dart';

import 'mocks/courts_mock.dart';
import 'mocks/venue_mock.dart' as venue;

CourtsMock _mockForToday() {
  final mock = CourtsMock();
  mock.response['date'] = dateOnly(DateTime.now());
  return mock;
}

Widget _section(CourtsMock mock) => ProviderScope(
  overrides: [apiProvider.overrideWithValue(mock.api)],
  child: const MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(child: CourtsSection(slug: 'sede-prueba')),
    ),
  ),
);

void main() {
  group('formateadores', () {
    test('precio conserva importes grandes y signo', () {
      expect(
        formatPrice(BigInt.parse('9007199254740993'), 'COP'),
        'COP 90.071.992.547.409,93',
      );
      expect(formatPrice(BigInt.zero, 'COP'), 'COP 0,00');
      expect(formatPrice(BigInt.from(1234), 'COP'), 'COP 12,34');
      expect(formatPrice(BigInt.from(-5), 'COP'), '-COP 0,05');
    });

    test('fecha local y hora en la zona horaria de la sede', () {
      final date = DateTime(2027, 1, 4);
      expect(dateOnly(date), '2027-01-04');
      expect(dateLabel(date), 'lun 4 ene 2027');
      final instant = DateTime.parse('2027-01-04T15:05:00Z');
      expect(slotTime(instant, timezone: 'America/Bogota'), '10:05');
      expect(slotTime(instant, timezone: 'Asia/Tokyo'), '00:05');
      expect(
        slotTime(instant, timezone: 'Zona/Inexistente'),
        slotTime(instant),
      );
      expect(slotTime(instant), slotTime(instant.toLocal()));
    });
  });

  testWidgets('presenta la cancha, su deporte, franja y precio exacto', (
    tester,
  ) async {
    final mock = _mockForToday();
    await tester.pumpWidget(_section(mock));
    await tester.pumpAndSettle();
    final slot = availability()['spaces'][0]['slots'][0] as Json;
    expect(find.text('Cancha principal'), findsOneWidget);
    expect(find.text('Fútbol'), findsOneWidget);
    expect(find.text('10:00 – 11:00'), findsOneWidget);
    expect(
      find.text(formatPrice(BigInt.parse(slot['priceMinor'] as String), 'COP')),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.sports_soccer), findsOneWidget);
    expect(mock.requests.single.queryParameters, {
      'date': dateOnly(DateTime.now()),
    });
  });

  testWidgets('convierte las franjas a la zona horaria de la sede', (
    tester,
  ) async {
    final mock = _mockForToday();
    mock.response['timezone'] = 'Asia/Tokyo';
    await tester.pumpWidget(_section(mock));
    await tester.pumpAndSettle();
    expect(find.text('00:00 – 01:00'), findsOneWidget);
    expect(find.text('15:00 – 16:00'), findsNothing);
  });

  testWidgets('sede sin canchas muestra un aviso', (tester) async {
    final mock = _mockForToday();
    mock.response['spaces'] = <Json>[];
    await tester.pumpWidget(_section(mock));
    await tester.pumpAndSettle();
    expect(
      find.text('No hay canchas disponibles para esta fecha.'),
      findsOneWidget,
    );
  });

  testWidgets('cancha sin franjas y franja no disponible', (tester) async {
    final mock = _mockForToday();
    final court = (mock.response['spaces'] as List<dynamic>).first as Json;
    final slots = court['slots'] as List<dynamic>;
    (slots.first as Json)['available'] = false;
    mock.response['spaces'] = <Json>[
      court,
      {
        'id': 'cancha-secundaria',
        'name': 'Cancha auxiliar',
        'slug': 'auxiliar',
        'sport': null,
        'presentationImageUrl': null,
        'slots': <Json>[],
      },
    ];
    await tester.pumpWidget(_section(mock));
    await tester.pumpAndSettle();
    expect(find.text('No disponible'), findsOneWidget);
    expect(find.text('Cancha auxiliar'), findsOneWidget);
    expect(
      find.text('Sin franjas disponibles para esta fecha.'),
      findsOneWidget,
    );
  });

  testWidgets('muestra error 404 y permite reintentar', (tester) async {
    final mock = _mockForToday()..status = 404;
    await tester.pumpWidget(_section(mock));
    await tester.pumpAndSettle();
    expect(
      find.text('El establecimiento o la cancha ya no está disponible.'),
      findsOneWidget,
    );
    mock.status = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Cancha principal'), findsOneWidget);
    expect(mock.requests, hasLength(2));
  });

  testWidgets('cambia de día y vuelve al día actual', (tester) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    final mock = _mockForToday();
    await tester.pumpWidget(_section(mock));
    await tester.pumpAndSettle();
    final previous = find.widgetWithIcon(IconButton, Icons.chevron_left);
    expect(tester.widget<IconButton>(previous).onPressed, isNull);
    mock.response['date'] = dateOnly(tomorrow);
    await tester.tap(find.byTooltip('Día siguiente'));
    await tester.pumpAndSettle();
    expect(find.text(dateLabel(tomorrow)), findsOneWidget);
    expect(mock.requests.last.queryParameters, {'date': dateOnly(tomorrow)});
    expect(tester.widget<IconButton>(previous).onPressed, isNotNull);
    mock.response['date'] = dateOnly(today);
    await tester.tap(previous);
    await tester.pumpAndSettle();
    expect(find.text(dateLabel(today)), findsOneWidget);
    expect(mock.requests.last.queryParameters, {'date': dateOnly(today)});
  });

  testWidgets('abre el selector de fecha y acepta la fecha inicial', (
    tester,
  ) async {
    final mock = _mockForToday();
    await tester.pumpWidget(_section(mock));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.calendar_month_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Elige la fecha'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Cancha principal'), findsOneWidget);
    expect(
      find.text(dateLabel(DateUtils.dateOnly(DateTime.now()))),
      findsOneWidget,
    );
  });

  testWidgets('la ficha de sede incluye la disponibilidad de canchas', (
    tester,
  ) async {
    final mock = _mockForToday();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          venueDetailProvider(venue.slug)
              .overrideWith((ref) async => venue.detail),
          apiProvider.overrideWithValue(mock.api),
        ],
        child: const MaterialApp(home: VenuePage(slug: venue.slug)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(venue.description), findsOneWidget);
    expect(find.text('Canchas'), findsOneWidget);
    expect(find.text('Cancha principal'), findsOneWidget);
  });
}
