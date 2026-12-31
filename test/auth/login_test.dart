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
    expect(find.text('Ingresa tu correo o tu celular.'), findsOneWidget);
    expect(find.text('Ingresa tu contraseña.'), findsOneWidget);
    expect(backend.requests, isEmpty);
  });
  testWidgets('rechaza un identificador que no es correo ni celular', (
    tester,
  ) async {
    await start(tester);
    await tester.enterText(find.byType(TextFormField).first, '12345');
    await tester.tap(find.widgetWithText(FilledButton, 'Iniciar sesión'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Ingresa un correo válido o un celular de 10 dígitos que empiece por 3.',
      ),
      findsOneWidget,
    );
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
  testWidgets('ingresa con celular mediante un código por WhatsApp', (
    tester,
  ) async {
    await start(tester);
    await tester.enterText(
      find.byType(TextFormField).first,
      '+57 300 123 4567',
    );
    await tester.pumpAndSettle();
    expect(find.text('Contraseña'), findsNothing);
    await tester.tap(
      find.widgetWithText(FilledButton, 'Enviar código por WhatsApp'),
    );
    await tester.pumpAndSettle();
    expect(backend.requests.last.path, 'auth/whatsapp/code');
    expect(backend.requests.last.data, {'phone': '3001234567'});
    expect(find.text('Código de WhatsApp'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).last, '123456');
    await tester.tap(find.widgetWithText(FilledButton, 'Ingresar con código'));
    await tester.pumpAndSettle();
    expect(
      backend.requests
          .firstWhere((request) => request.path == 'auth/whatsapp/verify')
          .data,
      {'phone': '3001234567', 'code': '123456', 'client': 'mobile'},
    );
    expect(vault.value, newRefresh);
    expect(find.textContaining('Encuentra canchas'), findsOneWidget);
  });
  testWidgets('una cédula no abre el acceso por WhatsApp', (tester) async {
    await start(tester);
    await tester.enterText(find.byType(TextFormField).first, '1012345678');
    await tester.pumpAndSettle();
    expect(find.text('Contraseña'), findsOneWidget);
    expect(find.text('Enviar código por WhatsApp'), findsNothing);
  });
  testWidgets('un código rechazado no abre sesión', (tester) async {
    await start(tester);
    await tester.enterText(find.byType(TextFormField).first, '3001234567');
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(FilledButton, 'Enviar código por WhatsApp'),
    );
    await tester.pumpAndSettle();
    backend.failRoute = 'auth/whatsapp/verify';
    backend.error = 401;
    await tester.enterText(find.byType(TextFormField).last, '000000');
    await tester.tap(find.widgetWithText(FilledButton, 'Ingresar con código'));
    await tester.pumpAndSettle();
    expect(find.text('Código incorrecto o vencido.'), findsOneWidget);
    expect(vault.value, isNull);
  });
  testWidgets('avisa cuando la API no pudo enviar el código por WhatsApp', (
    tester,
  ) async {
    await start(tester);
    backend.failRoute = 'auth/whatsapp/code';
    backend.error = 503;
    await tester.enterText(find.byType(TextFormField).first, '300 123 4567');
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(FilledButton, 'Enviar código por WhatsApp'),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'No pudimos enviar el código por WhatsApp. Intenta de nuevo en unos minutos.',
      ),
      findsOneWidget,
    );
    expect(find.text('Código de WhatsApp'), findsNothing);
  });
  testWidgets('desde el acceso se abre el registro de usuario', (tester) async {
    await start(tester);
    final link = find.widgetWithText(TextButton, 'Crear usuario');
    await tester.ensureVisible(link);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.text('Nombres'), findsOneWidget);
    expect(find.text('Cédula'), findsOneWidget);
  });

  testWidgets('conserva el código si solo cambia el formato del número', (
    tester,
  ) async {
    await start(tester);
    await tester.enterText(find.byType(TextFormField).first, '3001234567');
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(FilledButton, 'Enviar código por WhatsApp'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Código de WhatsApp'), findsOneWidget);

    await tester.enterText(
      find.byType(TextFormField).first,
      '+57 300 123 4567',
    );
    await tester.pumpAndSettle();

    expect(find.text('Código de WhatsApp'), findsOneWidget);
    expect(
      backend.requests.where((request) => request.path == 'auth/whatsapp/code'),
      hasLength(1),
    );
  });

  testWidgets('descarta el código cuando cambia el número', (tester) async {
    await start(tester);
    await tester.enterText(find.byType(TextFormField).first, '3001234567');
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(FilledButton, 'Enviar código por WhatsApp'),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, '123456');
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).first, '3001234568');
    await tester.pumpAndSettle();

    expect(find.text('Código de WhatsApp'), findsNothing);
    expect(
      find.widgetWithText(FilledButton, 'Enviar código por WhatsApp'),
      findsOneWidget,
    );
    expect(
      backend.requests.where(
        (request) => request.path == 'auth/whatsapp/verify',
      ),
      isEmpty,
    );
  });

  testWidgets('reenviar el código no exige el código anterior', (tester) async {
    await start(tester);
    await tester.enterText(find.byType(TextFormField).first, '3001234567');
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(FilledButton, 'Enviar código por WhatsApp'),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, 'Reenviar código'));
    await tester.pumpAndSettle();

    expect(find.text('Ingresa el código de 6 dígitos.'), findsNothing);
    expect(
      backend.requests.where((request) => request.path == 'auth/whatsapp/code'),
      hasLength(2),
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Ingresar con código'));
    await tester.pumpAndSettle();
    expect(find.text('Ingresa el código de 6 dígitos.'), findsOneWidget);
    expect(
      backend.requests.where(
        (request) => request.path == 'auth/whatsapp/verify',
      ),
      isEmpty,
    );
  });

  testWidgets('el botón de visibilidad anuncia la acción correcta', (
    tester,
  ) async {
    await start(tester);
    expect(find.byTooltip('Mostrar contraseña'), findsOneWidget);
    expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);

    await tester.tap(find.byTooltip('Mostrar contraseña'));
    await tester.pump();

    expect(find.byTooltip('Ocultar contraseña'), findsOneWidget);
    expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
  });

  testWidgets('la recuperación solo acepta correo y no habla de WhatsApp', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Olvidé mi contraseña'));
    await tester.pumpAndSettle();
    expect(find.text('Recupera tu cuenta'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, '3001234567');
    await tester.tap(find.widgetWithText(FilledButton, 'Enviar enlace'));
    await tester.pumpAndSettle();
    expect(find.text('Ingresa un correo válido.'), findsOneWidget);
    expect(
      backend.requests.where(
        (request) => request.path == 'auth/password/forgot',
      ),
      isEmpty,
    );

    backend.failRoute = 'auth/password/forgot';
    backend.error = 503;
    await tester.enterText(
      find.byType(TextFormField).first,
      'cliente@example.test',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Enviar enlace'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'No pudimos completar la solicitud. Intenta de nuevo en unos minutos.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('WhatsApp'), findsNothing);
  });

  testWidgets('un error del acceso por correo no menciona WhatsApp', (
    tester,
  ) async {
    backend.failRoute = 'auth/login';
    backend.error = 503;
    await start(tester);
    await signIn(tester);

    expect(
      find.text(
        'No pudimos completar la solicitud. Intenta de nuevo en unos minutos.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('WhatsApp'), findsNothing);
  });
}
