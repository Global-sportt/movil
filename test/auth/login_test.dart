import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movil/app/app.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/auth/session_repository.dart';
import 'package:movil/features/discovery/venue_banner.dart';

import 'mocks/session_mock.dart';

void main() {
  late MockBackend backend;
  late MemoryVault vault;
  setUp(() {
    backend = MockBackend();
    vault = MemoryVault();
  });
  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          apiProvider.overrideWithValue(backend.api),
          configProvider.overrideWithValue(testing),
          vaultProvider.overrideWithValue(vault),
        ],
        child: const GlobalSport(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> signIn(WidgetTester tester) async {
    await tester.enterText(find.byType(TextFormField).first, email);
    await tester.enterText(find.byType(TextFormField).last, password);
    await tester.tap(find.widgetWithText(FilledButton, 'Iniciar sesión'));
    await tester.pumpAndSettle();
  }

  testWidgets('valida ambos campos sin llamar a la API', (tester) async {
    await start(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Iniciar sesión'));
    await tester.pumpAndSettle();
    expect(find.text('Ingresa un correo válido.'), findsOneWidget);
    expect(find.text('Ingresa tu contraseña.'), findsOneWidget);
    expect(backend.requests, isEmpty);
  });
  testWidgets('maneja credenciales inválidas sin guardar sesión', (
    tester,
  ) async {
    backend.error = 401;
    await start(tester);
    await signIn(tester);
    expect(find.text('Correo o contraseña incorrectos.'), findsOneWidget);
    expect(vault.value, isNull);
  });
  testWidgets('la pantalla de conexión permite volver', (tester) async {
    await start(tester);
    await tester.tap(find.text('Comprobar conexión'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Conexión disponible'), findsOneWidget);
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNWidgets(2));
  });
  testWidgets('el cliente elige ciudad y puede salir sin compartir GPS', (
    tester,
  ) async {
    await start(tester);
    await signIn(tester);
    await tester.tap(find.text('Elegir ciudad manualmente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buscar ciudad'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(city).last);
    await tester.pumpAndSettle();
    expect(find.text(venue), findsOneWidget);
    expect(backend.requests.last.queryParameters, {'city': city});
    await tester.tap(find.byType(VenueBanner));
    await tester.pumpAndSettle();
    expect(find.text('Establecimiento'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(Scaffold).last,
        matching: find.text(venue),
      ),
      findsOneWidget,
    );
    expect(find.text(city), findsOneWidget);
    await tester.tap(find.byTooltip('Volver'));
    await tester.pumpAndSettle();
    expect(find.text(venue), findsOneWidget);
    await tester.tap(find.byTooltip('Cerrar sesión'));
    await tester.pumpAndSettle();
    expect(vault.value, isNull);
    expect(find.byType(TextFormField), findsNWidgets(2));
  });
}
