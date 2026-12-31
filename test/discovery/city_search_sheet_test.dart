import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movil/features/discovery/city_search_sheet.dart';

class _City {
  const _City(this.name, this.department);
  final String name;
  final String department;
}

void main() {
  const cities = [
    _City('Cali', 'Valle del Cauca'),
    _City('Bogotá', 'Bogotá D.C.'),
  ];

  Widget sheet(double inset) => MaterialApp(
    home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(viewInsets: EdgeInsets.only(bottom: inset)),
        child: CitySearchSheet<_City>(
          cities: cities,
          nameOf: (city) => city.name,
          departmentOf: (city) => city.department,
        ),
      ),
    ),
  );

  testWidgets('conserva el filtro cuando cambian los insets del teclado', (
    tester,
  ) async {
    await tester.pumpWidget(sheet(0));
    await tester.enterText(find.byType(TextField), 'Cali');
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ListTile, 'Cali'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Bogotá'), findsNothing);

    // Ocultar el teclado cambia `viewInsets` y reconstruye la hoja.
    await tester.pumpWidget(sheet(320));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ListTile, 'Cali'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Bogotá'), findsNothing);
  });
}
