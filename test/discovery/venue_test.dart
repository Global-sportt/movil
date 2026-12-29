import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/discovery/venue_page.dart';
import 'package:movil/features/discovery/venue_banner.dart';

import 'mocks/venue_mock.dart';

void main() {
  testWidgets('presenta distancia y dirección y abre la sede correcta', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          venueDetailProvider(slug).overrideWith((ref) async => detail),
        ],
        child: const MaterialApp(
          home: Scaffold(body: VenueBanner(venue: banner)),
        ),
      ),
    );
    expect(find.text(address), findsOneWidget);
    expect(find.text('2.5 km'), findsOneWidget);
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
    expect(find.text(description), findsOneWidget);
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    expect(find.text(description), findsNothing);
  });
  testWidgets('sede sin slug no navega ni inventa distancia', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: VenueBanner(venue: unavailableBanner)),
      ),
    );
    expect(tester.widget<InkWell>(find.byType(InkWell).first).onTap, isNull);
    expect(find.textContaining('km'), findsNothing);
  });
  testWidgets('muestra un icono cuando la foto no carga', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: VenueBanner(
            venue: (
              slug: slug,
              name: name,
              address: null,
              photo: 'https://example.test/sede.jpg',
              distance: null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.sports_soccer), findsOneWidget);
  });
  testWidgets('muestra carga y luego descripción completa', (tester) async {
    final pending = Completer<Json>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          venueDetailProvider(slug).overrideWith((ref) => pending.future),
        ],
        child: const MaterialApp(home: VenuePage(slug: slug)),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    pending.complete(detail);
    await tester.pumpAndSettle();
    expect(find.text(description), findsOneWidget);
    expect(find.text(address), findsOneWidget);
  });
  testWidgets('permite recuperar el detalle después de un error', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          venueDetailProvider(slug).overrideWith((ref) async {
            if (attempts++ == 0) throw const Failure(Problem.connection);
            return detail;
          }),
        ],
        child: const MaterialApp(home: VenuePage(slug: slug)),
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
    expect(find.text(description), findsOneWidget);
  });
  test('rechaza detalle sin nombre', () async {
    final dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (r, h) => h.resolve(
            Response<Object?>(requestOptions: r, data: invalidDetail),
          ),
        ),
      );
    final container = ProviderContainer(
      overrides: [apiProvider.overrideWithValue(Api(dio))],
    );
    addTearDown(container.dispose);
    await expectLater(
      container.read(venueDetailProvider(slug).future),
      throwsA(isA<Failure>()),
    );
  });
}
