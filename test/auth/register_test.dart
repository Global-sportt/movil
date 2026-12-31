import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movil/app/app.dart';
import 'package:movil/core/api.dart';
import 'package:movil/features/auth/session_repository.dart';

import 'mocks/session_mock.dart';

void main() {
  late MockBackend backend;
  late MemoryVault vault;
  setUp(() {
    backend = MockBackend();
    vault = MemoryVault();
  });

  Future<void> openRegister(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 2400);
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
    await tester.tap(find.widgetWithText(TextButton, 'Crear usuario'));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, int index, String text) async {
    final field = find.byType(TextFormField).at(index);
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.enterText(field, text);
    await tester.pump();
  }

  Future<void> tapOn(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> fillForm(WidgetTester tester) async {
    await type(tester, 0, ' Camila ');
    await type(tester, 1, 'Ríos');
    await type(tester, 2, '1.012.345.678');
    await type(tester, 3, 'Camila@Example.test');
    await tapOn(tester, find.byType(TextFormField).at(4));
    await tester.tap(find.text('ACEPTAR'));
    await tester.pumpAndSettle();
    await type(tester, 5, 'Calle 45 #12-34');
    await tapOn(tester, find.widgetWithText(OutlinedButton, 'Elegir ciudad'));
    await tester.tap(find.text(city).last);
    await tester.pumpAndSettle();
    await type(tester, 6, 'una-frase-larga-y-facil');
    await type(tester, 7, 'una-frase-larga-y-facil');
  }

  testWidgets('exige los campos obligatorios sin llamar a la API', (
    tester,
  ) async {
    await openRegister(tester);
    await tapOn(tester, find.widgetWithText(FilledButton, 'Crear usuario'));
    expect(find.text('Ingresa tus nombres.'), findsOneWidget);
    expect(find.text('Ingresa tus apellidos.'), findsOneWidget);
    expect(find.text('Ingresa una cédula de 6 a 10 dígitos.'), findsOneWidget);
    expect(find.text('Ingresa tu correo.'), findsOneWidget);
    expect(
      find.text('Elige una fecha válida (mayor de 13 años).'),
      findsOneWidget,
    );
    expect(find.text('Ingresa la dirección.'), findsOneWidget);
    expect(find.text('Selecciona una ciudad de la lista.'), findsOneWidget);
    expect(
      find.text('La contraseña debe tener al menos 12 caracteres.'),
      findsOneWidget,
    );
    expect(find.text('Confirma la contraseña.'), findsOneWidget);
    expect(
      backend.requests.where((request) => request.path == 'auth/register'),
      isEmpty,
    );
  });

  testWidgets('registra al usuario y avisa que debe verificar el correo', (
    tester,
  ) async {
    await openRegister(tester);
    await fillForm(tester);
    expect(find.text('$city, Valle del Cauca'), findsOneWidget);
    await tapOn(tester, find.widgetWithText(FilledButton, 'Crear usuario'));
    String two(int value) => value.toString().padLeft(2, '0');
    final now = DateTime.now();
    final birth = DateTime(now.year - 18, now.month, now.day);
    expect(backend.requests.last.path, 'auth/register');
    expect(backend.requests.last.data, {
      'firstName': 'Camila',
      'lastName': 'Ríos',
      'nationalId': '1012345678',
      'email': 'camila@example.test',
      'residenceAddress': 'Calle 45 #12-34',
      'residenceCountry': 'CO',
      'residenceCityCode': '76001',
      'residenceCity': city,
      'birthDate': '${birth.year}-${two(birth.month)}-${two(birth.day)}',
      'sex': 'masculino',
      'password': 'una-frase-larga-y-facil',
    });
    expect(vault.value, isNull);
    expect(find.text('Revisa tu correo'), findsOneWidget);
    expect(
      find.text('Revisa tu correo para verificar la cuenta.'),
      findsOneWidget,
    );
  });

  testWidgets('informa el rechazo de la API sin abrir sesión', (tester) async {
    await openRegister(tester);
    backend.failRoute = 'auth/register';
    backend.error = 429;
    await fillForm(tester);
    await tapOn(tester, find.widgetWithText(FilledButton, 'Crear usuario'));
    expect(
      find.text('Demasiados intentos. Espera un momento.'),
      findsOneWidget,
    );
    expect(find.text('Revisa tu correo'), findsNothing);
    expect(vault.value, isNull);
  });

  testWidgets('el botón de visibilidad anuncia la acción correcta', (
    tester,
  ) async {
    await openRegister(tester);
    expect(find.byTooltip('Mostrar contraseña'), findsOneWidget);

    await tester.tap(find.byTooltip('Mostrar contraseña'));
    await tester.pump();

    expect(find.byTooltip('Ocultar contraseña'), findsOneWidget);
  });
}
